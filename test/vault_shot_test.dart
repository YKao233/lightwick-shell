// 收藏页离屏渲染：跑真实 VaultPage + AppDock，导出 PNG 供视觉校准。
// 数据取自本机 /api/vault/list 实返回的 14 条收藏，不虚构。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/app_dock.dart';
import 'package:lightwick_shell/api.dart';
import 'package:lightwick_shell/theme.dart';
import 'package:lightwick_shell/vault_page.dart';

const _out = '/home/yao/灯芯/日常/项目/小花手帐/交付物/Hana-Soft-Bento/work';
const _cjk = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';
const _thumbs = '$_out/vault-thumbs';
const _icons =
    '/home/yao/toolchains/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';

Future<ByteData> _bytes(String path) async =>
    ByteData.view(Uint8List.fromList(await File(path).readAsBytes()).buffer);

Future<void> _loadFonts() async {
  // 测试环境默认字体会把字画成方块。Noto Sans CJK 同时覆盖中英文，
  // 并且按 kSansFallback 里的家族名各注册一份 —— TextSpan 的 fontFamilyFallback
  // 只有登记过的家族才生效，否则回落到测试用的 Ahem（实心方块）。
  final loaders = <Future<void>>[
    for (final family in ['Shot', ...kSansFallback])
      (FontLoader(family)..addFont(_bytes(_cjk))).load(),
    (FontLoader('MaterialIcons')..addFont(_bytes(_icons))).load(),
  ];
  await Future.wait(loaders);
}

VaultItem _i(String name, int size, String kind, String ext, int mtime) =>
    VaultItem(name: name, size: size, mtime: mtime, kind: kind, ext: ext);

List<VaultItem> _items() => [
  _i(
    'Screenrecorder-2026-11-30-23-16-21-50.mp4',
    7879721,
    'video',
    'mp4',
    1796051801,
  ),
  _i(
    'Screenrecorder-2026-11-30-22-19-44-261.mp4',
    7447257,
    'video',
    'mp4',
    1796048733,
  ),
  _i('1795925571091.jpg', 344586, 'image', 'jpg', 1795925573),
  _i('判断-摇晃香槟瓶内压力-20261127.md', 2684, 'doc', 'md', 1795760898),
  _i(
    'does shaking increase the pressure inside a bottle of champagne.pdf',
    1168868,
    'doc',
    'pdf',
    1795753692,
  ),
  _i('防焊全流程工艺认知与工程知识库_V1.0.xlsx', 48592, 'doc', 'xlsx', 1795697424),
  _i(
    '一句话让 DeepSeek 做出好看的页面，还能看着它边写边画｜DSH 设计工作台.mp4',
    3903078,
    'video',
    'mp4',
    1795442888,
  ),
  _i('8分钟带你了解移动应用UI的一切（新手友好）.mp4', 24150917, 'video', 'mp4', 1795276590),
  _i('Flutter agent SKILL 近期更新-20261121.md', 3012, 'doc', 'md', 1795270002),
  _i('Flutter应用也能跑AI代理，这功能太炸裂-20261121.md', 1677, 'doc', 'md', 1795269929),
  _i(
    'Screenrecorder-2026-11-19-11-44-20-5-20261119-114522.mp4',
    6805531,
    'video',
    'mp4',
    1795059924,
  ),
  _i(
    'Fable5.2 不到5MB的摄影模拟器游戏 真实物理摄影模拟.mp4',
    50151532,
    'video',
    'mp4',
    1794753294,
  ),
  _i('科技爱好者周刊（第 419 期）：机房来了，写字楼走了-20261115.md', 19351, 'doc', 'md', 1794749648),
  _i('富士XT6 XH2 XH2S选择-20261115.md', 1629, 'doc', 'md', 1794749585),
];

Future<void> _render(
  WidgetTester tester, {
  required String name,
  required Brightness brightness,
  required Size size,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final base = buildTheme(brightness);
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: base.textTheme.apply(fontFamily: 'Shot'),
        primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Shot'),
      ),
      home: RepaintBoundary(
        key: key,
        child: Scaffold(
          backgroundColor: brightness == Brightness.dark
              ? HomeSkin.dark.desk
              : HomeSkin.light.desk,
          body: VaultPage(
            dockClearance: 84,
            load: (_) async => _items(),
            thumb: _thumbFor,
          ),
          bottomNavigationBar: AppDock(
            skin: brightness == Brightness.dark
                ? HomeSkin.dark
                : HanaSkin.lightChrome,
            current: 2,
            onPick: (_) {},
            hana: true,
            liquidGlass: true,
          ),
        ),
      ),
    ),
  );
  // 缩略图用真实接口裁好的图（已提前落盘），预热后截图。
  await tester.runAsync(() async {
    final ctx = tester.element(find.byType(VaultPage));
    for (final it in _items()) {
      final provider = _thumbFor(it);
      // 没有缩略图的条目本来就落回图标，不用预热（空的图片数据会报错）。
      if (provider is! FileImage) continue;
      await precacheImage(provider, ctx);
    }
  });
  await tester.pumpAndSettle(const Duration(milliseconds: 200));

  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  final png = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });
  File('$_out/$name.png').writeAsBytesSync(png!);
}

/// 服务端只给图片/视频/md 裁了缩略图，其余条目本来就落回图标，这里保持一致。
ImageProvider _thumbFor(VaultItem it) {
  final i = _items().indexWhere((x) => x.name == it.name);
  for (final ext in const ['png', 'jpg']) {
    final f = File('$_thumbs/${i.toString().padLeft(2, '0')}.$ext');
    if (f.existsSync()) return FileImage(f);
  }
  return MemoryImage(Uint8List(0));
}

void main() {
  testWidgets('收藏页 · 390 浅色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _render(
      tester,
      name: 'render-vault',
      brightness: Brightness.light,
      size: const Size(390, 844),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('收藏页 · 390 深色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _render(
      tester,
      name: 'render-vault-dark',
      brightness: Brightness.dark,
      size: const Size(390, 844),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('收藏页 · 360 浅色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _render(
      tester,
      name: 'render-vault-360',
      brightness: Brightness.light,
      size: const Size(360, 780),
    );
    expect(tester.takeException(), isNull);
  });
}
