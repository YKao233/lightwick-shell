import 'dart:convert';

import 'package:http/http.dart' as http;

import 'hand_config.dart';

/// 手帐服务地址（和安卓壳里的 HOME 是同一个）。
/// 名字解析不了的时候说明手机没连上家里的网络 / Tailscale。
/// 公开仓库里不写具体地址，构建时必须自己指定（末尾带 /）：
///   flutter build apk --dart-define=HAND_BASE=https://你的主机:8443/
/// 本机调试可以指到模拟器访问宿主机的地址：
///   flutter build apk --dart-define=HAND_BASE=http://10.0.2.2:8765/
const String _kBuiltinBase = String.fromEnvironment('HAND_BASE');

/// 运行时优先用配对来的地址（见 hand_config.dart）；没配对过就退回编译期那份。
/// 保留 const 兜底还有个副作用是好的：build.sh 会回读 libapp.so 确认地址编进去了。
String get kBaseUrl =>
    HandConfig.base.isNotEmpty ? HandConfig.base : _kBuiltinBase;

/// 手帐面板口令（就是电脑上的 .harness-token）。
/// 服务器把「项目面板 / 工程师档案」这类接口放在一道 Cookie 后面，
/// 平时是在浏览器里打开 /panel?key=… 输一次、这台设备就记住了；
/// 但 WebView 壳里没人会去输这串东西，所以构建时把口令注进来，壳启动就写进 Cookie。
/// 构建：flutter build apk --dart-define=PANEL_KEY=$(cat ~/灯芯/日常/.harness-token)
const String _kBuiltinPanelKey = String.fromEnvironment('PANEL_KEY');

/// 配过对就用后端发的设备 token（服务端存 sha256，可撤销），否则用编译期口令。
String get kPanelKey =>
    HandConfig.token.isNotEmpty ? HandConfig.token : _kBuiltinPanelKey;

/// 打开同站网页前的「握手」地址。
///
/// 为什么不能只靠 main() 里那次 setCookie：Android 的 CookieManager 要求给它一个
/// 带 scheme 的 URL，插件只把 domain 原样传下去；域名裸着传过去，写没写进去全看
/// 系统心情（实测就是没进去，页面里 fetch 回来 401）。
/// 这里改成让服务器自己下发 Set-Cookie，再 302 到目标页——标准路径，WebView 一定收。
/// 非同站地址原样返回，不动外链。
String panelLoginUrl(String target) {
  if (kPanelKey.isEmpty) return target;
  final Uri u;
  final Uri base;
  try {
    u = Uri.parse(target);
    base = Uri.parse(kBaseUrl);
  } catch (_) {
    return target;
  }
  if (u.host.isEmpty || u.host != base.host) return target;
  // 带 # 的是壳内的视图路由（index.html?shell=1#library），那一跳会把锚点弄丢，
  // 而且这些视图不需要口令接口：原样加载。
  if (u.hasFragment) return target;
  final next = '${u.path}${u.hasQuery ? '?${u.query}' : ''}';
  return '${base.origin}/__panel_login'
      '?key=${Uri.encodeComponent(kPanelKey)}'
      '&next=${Uri.encodeComponent(next)}';
}

class HandItem {
  final String title;
  final String path;
  final int mtime;
  final int size;

  const HandItem({
    required this.title,
    required this.path,
    required this.mtime,
    required this.size,
  });

  DateTime get updated =>
      DateTime.fromMillisecondsSinceEpoch(mtime, isUtc: true);

  String get sizeLabel =>
      size > 0 ? '${(size / 1024).round().clamp(1, 999999)} KB' : '';

  static int _ms(Object? v) {
    final n = (v is num) ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
    if (n == 0) return 0;
    return n < 100000000000 ? n * 1000 : n;
  }

  factory HandItem.fromJson(Map<String, dynamic> j) => HandItem(
    title: (j['title'] as String?)?.trim().isNotEmpty == true
        ? (j['title'] as String).trim()
        : (j['file'] as String? ?? '未命名').replaceAll(RegExp(r'\.html?$'), ''),
    path: j['path'] as String? ?? '',
    // 服务端给的是秒，页面里统一用毫秒
    mtime: _ms(j['mtime']),
    size: (j['size'] as num?)?.toInt() ?? 0,
  );
}

class HandGroup {
  final String name;
  final List<HandItem> items;

  const HandGroup({required this.name, required this.items});

  factory HandGroup.fromJson(Map<String, dynamic> j) => HandGroup(
    name: (j['name'] as String? ?? '').trim(),
    items: ((j['items'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(HandItem.fromJson)
        .where((it) => it.path.isNotEmpty)
        .toList(growable: false),
  );
}

/// 一条「已隐藏的手帐」。设置页那行只数数量，点开才要标题。
class HiddenItem {
  final String path;
  final String title;
  final bool exists;

  const HiddenItem({
    required this.path,
    required this.title,
    required this.exists,
  });

  factory HiddenItem.fromJson(Map<String, dynamic> j) => HiddenItem(
    path: (j['path'] as String? ?? '').trim(),
    title: (j['title'] as String? ?? '').trim().isNotEmpty
        ? (j['title'] as String).trim()
        : (j['file'] as String? ?? '未命名'),
    // 服务端给 exists:false 表示源文件已经不在了，标题只是占位
    exists: j['exists'] != false,
  );
}

class HandData {
  final List<HandGroup> groups;
  final int hiddenCount;

  /// 已隐藏的条目；老调用方只关心数量，这个列表可以空着。
  final List<HiddenItem> hidden;

  const HandData({
    required this.groups,
    required this.hiddenCount,
    this.hidden = const <HiddenItem>[],
  });

  List<HandItem> get all => [for (final g in groups) ...g.items];

  /// 最近改过的几条，首页最上面那一栏用它。
  List<HandItem> recent({int take = 5}) {
    final list = all.where((it) => it.mtime > 0).toList()
      ..sort((a, b) => b.mtime.compareTo(a.mtime));
    return list.take(take).toList(growable: false);
  }

  int get latestMtime =>
      all.fold<int>(0, (m, it) => it.mtime > m ? it.mtime : m);
}

/// 工具页上不常变的那两个数：今天的 Token、书架上的小说。
/// 拿不到就留 null，工具页显示破折号，不挡别的卡。
class ToolStats {
  final int? todayTokens;
  final int? novelCount;
  final DateTime? generatedAt;

  const ToolStats({this.todayTokens, this.novelCount, this.generatedAt});

  bool get hasAny => todayTokens != null || novelCount != null;
}

class HandApi {
  final http.Client _client;
  HandApi([http.Client? client]) : _client = client ?? http.Client();

  Future<HandData> fetch() async {
    if (kBaseUrl.isEmpty) {
      throw const HandApiError(
        '这个包没配手帐服务地址（打包时漏了 HAND_BASE），重装带地址的新包',
      );
    }
    final uri = Uri.parse('${kBaseUrl}api/reports');
    final headers = <String, String>{'Cache-Control': 'no-cache'};
    if (kPanelKey.isNotEmpty) headers['Cookie'] = 'harness_panel=$kPanelKey';
    final res = await _client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw HandApiError('服务回了 ${res.statusCode}');
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is! Map<String, dynamic> || body['groups'] is! List) {
      throw const HandApiError('列表格式看不懂');
    }
    final groups = (body['groups'] as List)
        .whereType<Map<String, dynamic>>()
        .map(HandGroup.fromJson)
        .where((g) => g.items.isNotEmpty)
        .toList(growable: false);
    final rawHidden = (body['hidden'] as List?) ?? const [];
    final hidden = rawHidden
        .whereType<Map<String, dynamic>>()
        .map(HiddenItem.fromJson)
        .where((it) => it.path.isNotEmpty)
        .toList(growable: false);
    return HandData(
      groups: groups,
      hiddenCount: rawHidden.length,
      hidden: hidden,
    );
  }

  /// 工具页那两个数：Token 快照里的今日用量，和小说书架上的本数。
  /// 两个请求各管各的，一个失败不影响另一个；失败就留 null。
  Future<ToolStats> fetchToolStats() async {
    final headers = <String, String>{'Cache-Control': 'no-cache'};
    if (kPanelKey.isNotEmpty) headers['Cookie'] = 'harness_panel=$kPanelKey';

    int? tokens;
    DateTime? generatedAt;
    try {
      final res = await _client
          .get(
            Uri.parse(urlFor('reports/Token面板/data/snapshot.json')),
            headers: headers,
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final body = jsonDecode(utf8.decode(res.bodyBytes));
        if (body is Map<String, dynamic>) {
          final summary = body['summary'];
          if (summary is Map) {
            final today = summary['today'];
            if (today is Map) {
              final v = today['tokens'];
              if (v is num) tokens = v.toInt();
            }
          }
          final at = body['generatedAt'];
          if (at is String) generatedAt = DateTime.tryParse(at)?.toLocal();
        }
      }
    } catch (_) {}

    int? novels;
    try {
      final res = await _client
          .get(Uri.parse('${kBaseUrl}api/novel/local'), headers: headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final body = jsonDecode(utf8.decode(res.bodyBytes));
        final books = body is Map ? body['books'] : null;
        if (books is List) novels = books.length;
      }
    } catch (_) {}

    return ToolStats(
      todayTokens: tokens,
      novelCount: novels,
      generatedAt: generatedAt,
    );
  }

  /// 报告里的相对路径 → 完整网址；中文目录要逐段编码。
  static String urlFor(String path) {
    final segs = path
        .split('/')
        .where((s) => s.isNotEmpty)
        .map(Uri.encodeComponent);
    return '$kBaseUrl${segs.join('/')}';
  }

  /// 开机面板：台式机在不在线（服务端去查 Tailscale）。
  /// 返回 null 表示「查不到」——和网页版那个 `dev.online===null` 是一个意思，
  /// 别把它当成「关机」，那样会把「开机」按钮误点亮。
  Future<bool?> wakeDeviceOnline(String device) async {
    final res = await _client
        .get(
          Uri.parse('${kBaseUrl}api/wol/devices'),
          headers: const {'Cache-Control': 'no-store'},
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw HandApiError('服务回了 ${res.statusCode}');
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is! Map) throw const HandApiError('设备列表格式看不懂');
    final devs = body['devices'];
    if (devs is! List) throw const HandApiError('设备列表格式看不懂');
    final hit = devs.whereType<Map>().firstWhere(
      (d) => d['key'] == device,
      orElse: () => const <String, dynamic>{},
    );
    if (hit.isEmpty) return null;
    final online = hit['online'];
    if (online is bool) return online;
    return null;
  }

  /// 发一张魔术包。服务端只认白名单里的设备，不碰别的。
  Future<void> wake(String device) async {
    final res = await _client
        .post(
          Uri.parse('${kBaseUrl}api/wol/wake'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'device': device}),
        )
        .timeout(const Duration(seconds: 15));
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is! Map || body['ok'] != true) {
      final why = body is Map
          ? (body['error'] ?? body['detail'] ?? '发送失败')
          : '发送失败';
      throw HandApiError('$why');
    }
  }

  /// 把一条已隐藏的手帐放回去。
  Future<void> unhide(String path) async {
    final res = await _client
        .post(
          Uri.parse('${kBaseUrl}api/unhide'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'path': path}),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw HandApiError('服务回了 ${res.statusCode}');
    }
  }
}

class HandApiError implements Exception {
  final String message;
  const HandApiError(this.message);
  @override
  String toString() => message;
}

/// 收藏夹里的一个文件。
class VaultItem {
  final String name;
  final int size;
  final int mtime; // 秒
  final String kind;
  final String ext;

  /// 服务端 vault_tags.json 里的标签，和网页版共用同一份。
  final List<String> tags;

  /// main / archive —— 归档箱里的是 archive。
  final String scope;

  /// 服务端硬盘上的绝对路径，复制给 Agent 用。
  final String path;

  const VaultItem({
    required this.name,
    required this.size,
    required this.mtime,
    required this.kind,
    required this.ext,
    this.tags = const [],
    this.scope = 'main',
    this.path = '',
  });

  factory VaultItem.fromJson(Map<String, dynamic> j) => VaultItem(
    name: (j['name'] as String?) ?? '',
    size: (j['size'] as num?)?.toInt() ?? 0,
    mtime: (j['mtime'] as num?)?.toInt() ?? 0,
    kind: (j['kind'] as String?) ?? '',
    ext: (j['ext'] as String?) ?? '',
    tags: ((j['tags'] as List?) ?? const [])
        .map((e) => '$e')
        .where((e) => e.isNotEmpty)
        .toList(growable: false),
    scope: (j['scope'] as String?) ?? 'main',
    path: (j['path'] as String?) ?? '',
  );

  bool get isMarkdown =>
      ext.toLowerCase() == 'md' || ext.toLowerCase() == 'markdown';
  bool get isArchived => scope == 'archive';

  DateTime get updated =>
      DateTime.fromMillisecondsSinceEpoch(mtime * 1000, isUtc: true).toLocal();

  String get dateLabel => '${updated.month}/${updated.day}';

  String get timeLabel {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(updated.hour)}:${two(updated.minute)}';
  }

  String get sizeLabel {
    if (size <= 0) return '';
    if (size < 1024) return '$size B';
    final kb = size / 1024;
    if (kb < 1024) return '${kb.round()} KB';
    return '${(kb / 1024).toStringAsFixed(1)} MB';
  }

  String get kindLabel {
    switch (kind) {
      case 'video':
        return '视频';
      case 'image':
        return '图片';
      case 'audio':
        return '音频';
      case 'doc':
        return '文档';
      default:
        return ext.isNotEmpty ? ext.toUpperCase() : '文件';
    }
  }

  String get thumbUrl =>
      '${kBaseUrl}api/vault/thumb?name=${Uri.encodeComponent(name)}';

  String get fileUrl =>
      '${kBaseUrl}api/vault/file?name=${Uri.encodeComponent(name)}';
}

extension VaultApi on HandApi {
  Map<String, String> get _vaultHeaders => {
    'Cache-Control': 'no-cache',
    'Content-Type': 'application/json',
    if (kPanelKey.isNotEmpty) 'Cookie': 'harness_panel=$kPanelKey',
  };

  Future<List<VaultItem>> fetchVault({String scope = 'main'}) async {
    final res = await _client
        .get(
          Uri.parse('${kBaseUrl}api/vault/list?scope=$scope'),
          headers: _vaultHeaders,
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw HandApiError('服务回了 ${res.statusCode}');
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is! Map<String, dynamic> || body['items'] is! List) {
      throw const HandApiError('收藏夹格式看不懂');
    }
    return (body['items'] as List)
        .whereType<Map<String, dynamic>>()
        .map(VaultItem.fromJson)
        .where((it) => it.name.isNotEmpty)
        .toList(growable: false);
  }

  Future<void> _vaultPost(String path, Map<String, dynamic> data) async {
    final res = await _client
        .post(
          Uri.parse('$kBaseUrl$path'),
          headers: _vaultHeaders,
          body: jsonEncode(data),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw HandApiError('服务回了 ${res.statusCode}');
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is Map && body['ok'] == false) {
      throw HandApiError('${body['error'] ?? '操作没成功'}');
    }
  }

  /// 归档 / 还原。和网页版写同一份 vault_archived.json。
  Future<void> vaultArchive(String name, bool on) =>
      _vaultPost('api/vault/archive', {'name': name, 'on': on});

  /// 覆盖写标签；传空数组就是清掉。
  Future<void> vaultSetTags(String name, List<String> tags) =>
      _vaultPost('api/vault/tags', {'name': name, 'tags': tags});

  /// 永久删除，不进回收站。调用前必须让用户确认。
  Future<void> vaultDelete(String name, {String scope = 'main'}) =>
      _vaultPost('api/vault/delete', {'name': name, 'scope': scope});

  /// 传一个文件进收藏夹。同名不覆盖，服务端会自动加 -1 后缀。
  Future<void> uploadVault(String name, List<int> bytes) async {
    final res = await _client
        .post(
          Uri.parse(
            '${kBaseUrl}api/vault/upload?name=${Uri.encodeQueryComponent(name)}',
          ),
          headers: {
            'Content-Type': 'application/octet-stream',
            if (kPanelKey.isNotEmpty) 'Cookie': 'harness_panel=$kPanelKey',
          },
          body: bytes,
        )
        .timeout(const Duration(minutes: 5));
    if (res.statusCode != 200) {
      throw HandApiError('上传失败（${res.statusCode}）');
    }
  }

  /// 把小笔记渲染成 HTML 片段（服务端 md_to_html 出来的），原生页拿去显示。
  Future<VaultDoc> vaultMarkdown(String name) async {
    final res = await _client
        .get(
          Uri.parse(
            '${kBaseUrl}api/vault/md?name=${Uri.encodeQueryComponent(name)}',
          ),
          headers: _vaultHeaders,
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw HandApiError('服务回了 ${res.statusCode}');
    }
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    if (body is! Map<String, dynamic> || body['html'] is! String) {
      throw const HandApiError('这篇笔记读不出来');
    }
    return VaultDoc(
      html: body['html'] as String,
      title: (body['title'] as String?) ?? '',
      link: (body['link'] as String?) ?? '',
    );
  }
}

/// 渲染好的小笔记：html 是正文片段，title / link 来自 frontmatter。
class VaultDoc {
  final String html;
  final String title;
  final String link;

  const VaultDoc({required this.html, required this.title, required this.link});
}

/// 用一次性配对码换设备 token（服务端 /api/pair/claim）。
/// 地址和口令都在 body 里，所以连没配对的 App 也能调——这是换机的唯一入口。
Future<Map<String, dynamic>> claimPair({
  required String base,
  required String code,
  String name = '',
}) async {
  final normalized = HandConfig.normalizeBase(base);
  if (normalized.isEmpty) {
    throw StateError('先填电脑地址');
  }
  final uri = Uri.parse('${normalized}api/pair/claim');
  final resp = await http
      .post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'code': code.trim(), 'name': name.trim()}),
      )
      .timeout(const Duration(seconds: 15));
  final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
  if (decoded is! Map) {
    throw StateError('对面回的不是 JSON（HTTP ${resp.statusCode}）');
  }
  return Map<String, dynamic>.from(decoded);
}
