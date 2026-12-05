import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 外观与配色的唯一真相。
///
/// 网页版把这两件事存在 localStorage 的 `desk-theme` / `hana-skin` 里，
/// 靠 `html[data-theme]` / `html[data-skin]` 生效。壳里如果只顾自己，
/// 就会出现「App 是深色、WebView 里的手帐还是浅色」的割裂——所以这里做双向同步：
///
///   · 原生改值 → 写本地文件（下次冷启动还在）+ 写 localStorage + 立刻改
///     `data-theme` / `data-skin`，还活着的 WebView 当场跟着变，不用重载；
///   · 网页里改了（比如她自己点网页上的切换）→ 下一次打开设置页时用
///     [pullFromWeb] 把 localStorage 读回来，本地文件被校正过去。
///
/// 网页里那两个函数（`applyTheme` / `applySkin`）住在 index.html 的 IIFE 里，
/// 外面调不到，所以设置属性这件事由这里照着它们的效果再做一遍——数值全部照抄，
/// 没有另创一套规则。写 `localStorage` 这一步保证将来整页重载后网页自己也对得上。
enum ThemeChoice { light, dark, system }

enum SkinChoice { a, b, c, d, e }

/// 五种配色的展示信息。前三格颜色直接取自网页设置页的 SW 表：
/// 桌面底 / 纸面 / 强调色，色卡上一眼看明白换成什么样子。
class SkinSpec {
  final SkinChoice id;
  final String name;
  final Color desk;
  final Color win;
  final Color accent;

  const SkinSpec(this.id, this.name, this.desk, this.win, this.accent);

  static const List<SkinSpec> all = <SkinSpec>[
    SkinSpec(
      SkinChoice.a,
      '米色手帐',
      Color(0xFFF2EEE2),
      Color(0xFFFCFAF4),
      Color(0xFF8D6BB8),
    ),
    SkinSpec(
      SkinChoice.b,
      '青蓝清爽',
      Color(0xFFE8F1F4),
      Color(0xFFF6FBFC),
      Color(0xFF2F7F86),
    ),
    SkinSpec(
      SkinChoice.c,
      '薄雾紫',
      Color(0xFFF1ECF6),
      Color(0xFFFBF8FD),
      Color(0xFF7B5BA6),
    ),
    SkinSpec(
      SkinChoice.d,
      '苔绿',
      Color(0xFFEAF1EA),
      Color(0xFFF7FAF6),
      Color(0xFF4F7A5C),
    ),
    SkinSpec(
      SkinChoice.e,
      '暮桃',
      Color(0xFFF6EAE8),
      Color(0xFFFDF7F5),
      Color(0xFFB5716A),
    ),
  ];

  static SkinSpec of(SkinChoice id) =>
      all.firstWhere((s) => s.id == id, orElse: () => all.first);
}

/// localStorage 那两个键名，网页里就是这么写的，一个字母都别改。
const String kThemeKey = 'desk-theme';
const String kSkinKey = 'hana-skin';

/// 把 `enum` 变回网页认的字符串。
String themeWire(ThemeChoice c) => switch (c) {
  ThemeChoice.light => 'light',
  ThemeChoice.dark => 'dark',
  ThemeChoice.system => 'system',
};

String skinWire(SkinChoice s) => s.name; // enum 名字就是 'a'…'e'

ThemeChoice? themeFromWire(String? raw) {
  switch ((raw ?? '').trim()) {
    case 'light':
      return ThemeChoice.light;
    case 'dark':
      return ThemeChoice.dark;
    case 'system':
      return ThemeChoice.system;
  }
  return null;
}

SkinChoice? skinFromWire(String? raw) {
  final v = (raw ?? '').trim();
  for (final s in SkinChoice.values) {
    if (s.name == v) return s;
  }
  return null;
}

/// 一个还活着的 WebView。壳里同时可能有几张（便笺、阅读器、收藏）。
///
/// 只要求两件能力：跑一段 JS，以及把一段 JS 的结果拿回来。
/// 移动端是 `runJavaScript` / `runJavaScriptReturningResult`，
/// 桌面端是 `executeScript`（同一个函数兼两用）。
class WebLink {
  final Future<void> Function(String js) run;
  final Future<String?> Function(String js)? eval;

  const WebLink({required this.run, this.eval});
}

/// 设置值的落盘方式。移动端落在 App 私有目录，桌面端落在 %APPDATA%，
/// 两边共用一个接口，测试里给个内存版就行。
abstract class SettingsStore {
  Future<Map<String, dynamic>> read();
  Future<void> write(Map<String, dynamic> data);
}

/// 一份什么都记不住的实现，读不到目录的时候兜底用。
class MemorySettingsStore implements SettingsStore {
  Map<String, dynamic> _data = <String, dynamic>{};

  @override
  Future<Map<String, dynamic>> read() async => Map.of(_data);

  @override
  Future<void> write(Map<String, dynamic> data) async => _data = Map.of(data);
}

/// 写在文件里的一份 JSON。移动端靠壳自己的 `filesDir` 通道拿目录，
/// 不走 shared_preferences：少一个原生插件，就少一处能崩的地方。
class FileSettingsStore implements SettingsStore {
  final String filePath;

  const FileSettingsStore(this.filePath);

  @override
  Future<Map<String, dynamic>> read() async {
    try {
      final f = File(filePath);
      if (!f.existsSync()) return <String, dynamic>{};
      final raw = jsonDecode(await f.readAsString());
      return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    } catch (_) {
      // 文件坏了就当没有：回默认值，比开不了机强。
      return <String, dynamic>{};
    }
  }

  @override
  Future<void> write(Map<String, dynamic> data) async {
    try {
      final f = File(filePath);
      f.parent.createSync(recursive: true);
      final tmp = File('$filePath.tmp');
      await tmp.writeAsString(jsonEncode(data));
      await tmp.rename(filePath);
    } catch (_) {
      // 存不下就这次先用着，下次冷启动回默认，不值得打断她。
    }
  }
}

/// 移动端的目录：问一遍原生那侧的 `filesDir` 通道（agent 也是这么拿的）。
Future<String> mobileSettingsPath() async {
  try {
    final dir = await const MethodChannel(
      'com.lightwick.handbook/paths',
    ).invokeMethod<String>('filesDir');
    if (dir != null && dir.isNotEmpty) return '$dir/settings/appearance.json';
  } catch (_) {}
  return '${Directory.systemTemp.path}/lightwick/appearance.json';
}

class ThemeController extends ChangeNotifier {
  ThemeController({
    ThemeChoice theme = ThemeChoice.system,
    SkinChoice skin = SkinChoice.a,
    SettingsStore? store,
  }) : _theme = theme,
       _skin = skin,
       _store = store ?? MemorySettingsStore();

  final SettingsStore _store;

  ThemeChoice _theme;
  SkinChoice _skin;

  ThemeChoice get theme => _theme;
  SkinChoice get skin => _skin;

  /// 是否已经跟磁盘/网页对过一次。设置页第一次打开时用它决定要不要先拉网页。
  bool _primed = false;
  bool get primed => _primed;

  /// 现在正活着的 WebView。
  final Set<WebLink> _links = <WebLink>{};

  String get themeWireValue => themeWire(_theme);
  String get skinWireValue => skinWire(_skin);

  /// 系统深色：跟随系统时真正决定明暗的就是它。
  bool isDark(BuildContext context) => switch (_theme) {
    ThemeChoice.dark => true,
    ThemeChoice.light => false,
    ThemeChoice.system =>
      MediaQuery.platformBrightnessOf(context) == Brightness.dark,
  };

  ThemeMode get mode => switch (_theme) {
    ThemeChoice.dark => ThemeMode.dark,
    ThemeChoice.light => ThemeMode.light,
    ThemeChoice.system => ThemeMode.system,
  };

  /// 冷启动：先把本地那份读进来。读不到就用构造时的默认值。
  Future<void> load() async {
    final data = await _store.read();
    final t = themeFromWire(data[kThemeKey] as String?);
    final s = skinFromWire(data[kSkinKey] as String?);
    var changed = false;
    if (t != null && t != _theme) {
      _theme = t;
      changed = true;
    }
    if (s != null && s != _skin) {
      _skin = s;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  Future<void> setTheme(ThemeChoice next) async {
    if (next == _theme) return;
    _theme = next;
    notifyListeners();
    await _persist();
    await pushToWeb();
  }

  Future<void> setSkin(SkinChoice next) async {
    if (next == _skin) return;
    _skin = next;
    notifyListeners();
    await _persist();
    await pushToWeb();
  }

  Future<void> _persist() => _store.write(<String, dynamic>{
    kThemeKey: themeWireValue,
    kSkinKey: skinWireValue,
  });

  /// 网页那边可能比本地新（她直接在网页里点过）。以网页为准，本地跟着改。
  ///
  /// 只在「网页读到的和本地的不一样」时才动，免得每次打开设置页都白刷一遍。
  Future<void> pullFromWeb() async {
    _primed = true;
    String? rawTheme;
    String? rawSkin;
    for (final link in _links) {
      final got = await _readLink(link);
      if (got == null) continue;
      rawTheme = got.$1 ?? rawTheme;
      rawSkin = got.$2 ?? rawSkin;
    }
    var changed = false;
    final t = themeFromWire(rawTheme);
    final s = skinFromWire(rawSkin);
    if (t != null && t != _theme) {
      _theme = t;
      changed = true;
    }
    if (s != null && s != _skin) {
      _skin = s;
      changed = true;
    }
    if (changed) {
      notifyListeners();
      await _persist();
    }
  }

  Future<(String?, String?)?> _readLink(WebLink link) async {
    final eval = link.eval;
    if (eval == null) return null;
    try {
      final raw = await eval(_readJs);
      if (raw == null) return null;
      // Android 回来的是 JSON 字符串（带引号的那种），桌面回来的是真对象。
      var text = raw.trim();
      if (text.isEmpty) return null;
      if (text.startsWith('"') && text.endsWith('"')) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is String) text = decoded;
        } catch (_) {}
      }
      final data = jsonDecode(text);
      if (data is! Map) return null;
      return (
        data[kThemeKey] as String?,
        data[kSkinKey] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  /// 新开一张网页：登记进来，等它加载完推一次值。
  void attach(WebLink link) => _links.add(link);

  void detach(WebLink link) => _links.remove(link);

  /// 把当前值推到所有活着的 WebView。
  Future<void> pushToWeb() async {
    final js = applyJs(_theme, _skin);
    for (final link in List<WebLink>.of(_links)) {
      try {
        await link.run(js);
      } catch (_) {
        // 某一张网页正在导航、或者已经销毁：跳过，它加载完会自己再要一次。
      }
    }
  }

  /// 单张网页加载完之后调：把值写进去，让页面一开就是对的颜色。
  Future<void> primeWeb(WebLink link) async {
    try {
      await link.run(applyJs(_theme, _skin));
    } catch (_) {}
  }

  /// 浏览器/WebView 里执行的那段：写 localStorage + 立刻改 DOM。
  ///
  /// 数值全部照抄 index.html 的 `applyTheme()` / `applySkin()`：
  /// 深色时 meta theme-color 是 #20232b，浅色是 #f2eee2，一个都没换。
  static String applyJs(ThemeChoice theme, SkinChoice skin) {
    final t = themeWire(theme);
    final s = skinWire(skin);
    return '''
(function(){
  try{
    var t='$t', s='$s';
    localStorage.setItem('$kThemeKey', t);
    localStorage.setItem('$kSkinKey', s);
    var r=document.documentElement;
    var dark = t==='dark' || (t==='system' && window.matchMedia && matchMedia('(prefers-color-scheme: dark)').matches);
    r.dataset.theme = dark?'dark':'light';
    r.setAttribute('data-skin', s);
    if (r.classList) r.classList.toggle('skin-b', s==='b');
    var m=document.querySelector('meta[name="theme-color"]');
    if(m) m.content = dark?'#20232b':'#f2eee2';
    document.querySelectorAll('[data-theme-choice]').forEach(function(b){
      b.setAttribute('aria-pressed', String(b.getAttribute('data-theme-choice')===t));
    });
    document.querySelectorAll('[data-skin-choice]').forEach(function(b){
      b.setAttribute('aria-pressed', String(b.getAttribute('data-skin-choice')===s));
    });
    if (window.__vaultSync) window.__vaultSync();
  }catch(e){}
})();
''';
  }

  static const String _readJs = '''
(function(){
  try{
    return JSON.stringify({
      '$kThemeKey': localStorage.getItem('$kThemeKey')||'',
      '$kSkinKey': localStorage.getItem('$kSkinKey')||''
    });
  }catch(e){ return '{}'; }
})();
''';
}

/// 让整棵树都能拿到同一个 controller。
class ThemeScope extends InheritedNotifier<ThemeController> {
  const ThemeScope({
    super.key,
    required ThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  /// build 里用：登记依赖，外观一改这一层就重建。
  static ThemeController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ThemeScope>();
    assert(scope?.notifier != null, 'ThemeScope 没挂上：main() 里包一层');
    return scope!.notifier!;
  }

  /// initState / dispose 里用：只读一眼，不登记依赖。
  /// 这两个时机调 `dependOnInheritedWidgetOfExactType` 会炸，所以走另一条路。
  static ThemeController? maybeOf(BuildContext context) {
    final el = context.getElementForInheritedWidgetOfExactType<ThemeScope>();
    return (el?.widget as ThemeScope?)?.notifier;
  }
}
