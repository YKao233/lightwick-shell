import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'agent/agent_page.dart';
import 'api.dart';
import 'theme.dart';

/// 手机分享：原生 ↔ Flutter 的通道，以及往手帐服务里写东西的几个调用。
///
/// 和 MainActivity.kt 里的 CHANNEL 是同一根线：
/// - 下行（Flutter → 原生）：share 唤起系统分享面板，getInitialShare 拿冷启动那份分享。
/// - 上行（原生 → Flutter）：incomingShare，App 已经开着时收到的新分享。
const MethodChannel _channel = MethodChannel('com.lightwick.handbook/share');

/// 别家 App 分享进来的一坨东西。文本和图片只会走其中一条。
class IncomingShare {
  final String id;
  final String type; // text | images
  final String text;
  final String subject;
  final List<String> files;
  final int failed;

  /// share = 别的 App 分享进来；clipboard = 回前台时从剪贴板捡到的链接。
  final String source;

  /// 面板里标题框的默认值；空就按 subject/text 现算。
  final String suggestedTitle;

  const IncomingShare({
    required this.id,
    required this.type,
    required this.text,
    required this.subject,
    required this.files,
    required this.failed,
    this.source = 'share',
    this.suggestedTitle = '',
  });

  bool get isImages => type == 'images' && files.isNotEmpty;

  factory IncomingShare.fromMap(Map<dynamic, dynamic> map) => IncomingShare(
    id: '${map['id'] ?? ''}',
    type: '${map['type'] ?? 'text'}',
    text: '${map['text'] ?? ''}',
    subject: '${map['subject'] ?? ''}',
    files: ((map['files'] as List?) ?? const [])
        .map((e) => '$e')
        .where((e) => e.isNotEmpty)
        .toList(growable: false),
    failed: (map['failed'] as num?)?.toInt() ?? 0,
    source: '${map['source'] ?? 'share'}',
    suggestedTitle: '${map['suggestedTitle'] ?? ''}',
  );
}

/// 分享进来的东西放这里；HomePage 监听它，弹「存进小花手帐」那一层。
class ShareInbox {
  static final ValueNotifier<IncomingShare?> pending = ValueNotifier(null);

  static bool _wired = false;
  static String? _lastId;

  /// main() 里先调它，再 runApp：保证冷启动那份不会漏。
  static Future<void> init() async {
    if (_wired) return;
    _wired = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'incomingShare' && call.arguments is Map) {
        _offer(IncomingShare.fromMap(call.arguments as Map));
      }
      return null;
    });
    try {
      final initial = await _channel.invokeMethod<dynamic>('getInitialShare');
      if (initial is Map) _offer(IncomingShare.fromMap(initial));
    } catch (_) {
      // 旧包/桌面端没有这个通道，静默就好。
    }
  }

  /// 外来的也走这里（剪贴板捡到的那份），同一份不重复弹。
  static void offer(IncomingShare share) {
    if (share.id.isNotEmpty && share.id == _lastId) return;
    _lastId = share.id;
    pending.value = share;
  }

  static void _offer(IncomingShare share) => offer(share);

  static void consume(IncomingShare share) {
    if (identical(pending.value, share)) pending.value = null;
  }

  /// 分享出去。原生那边用自己的 Activity 起 chooser，返回有没有起来。
  static Future<bool> shareText({
    String? title,
    required String text,
    String? url,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('share', <String, String>{
        'title': title ?? '',
        'text': text,
        'url': url ?? '',
      });
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

/// 剪贴板里的链接：B站/小红书这类 App 里点「复制链接」，回到小花手帐时
/// 自动当成一次分享，弹同一张「存进收藏夹」——不用再进收藏页复制一遍。
///
/// 只在 App 回到前台时扫一眼，只认文本里的 http(s) 链接；同一条链接
/// [cooldown] 内不重复弹（关掉面板、反复切前台都不会再来一次），
/// 上次弹过的记在应用私有目录里，冷启动也不会重弹。
class ClipboardInbox {
  ClipboardInbox._();

  static const Duration cooldown = Duration(minutes: 30);
  static const String _seenName = 'clipboard-seen.txt';

  /// 链接后面多半黏着中文（小红书「…，复制本条信息」、B 站「…这个会弹嘛」），
  /// 所以只认 ASCII 可见字符：一碰到汉字/全角标点就断。
  static final RegExp _url = RegExp(
    r'''https?://[\x21-\x7E]+''',
    caseSensitive: false,
  );

  static String? _lastSig;
  static DateTime? _lastAt;
  static bool _loaded = false;

  /// 有链接就包成一次分享；没链接、刚弹过、读不到剪贴板都返回 null。
  static Future<IncomingShare?> scan() async {
    String raw;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      raw = (data?.text ?? '').trim();
    } catch (_) {
      return null;
    }
    if (raw.isEmpty) return null;
    final match = _url.firstMatch(raw);
    if (match == null) return null;
    final url = _trimTail(match.group(0) ?? '');
    if (url.length < 12) return null;
    final text = raw.length > 4000 ? raw.substring(0, 4000) : raw;
    final sig = '$url\u0001${text.length}';
    await _loadSeen();
    final last = _lastAt;
    if (sig == _lastSig &&
        last != null &&
        DateTime.now().difference(last) < cooldown) {
      return null;
    }
    await _remember(sig);
    return IncomingShare(
      id: 'clip:$sig',
      type: 'text',
      text: text,
      subject: '',
      files: const [],
      failed: 0,
      source: 'clipboard',
      suggestedTitle: '剪贴板 · ${ShareSaver.dateStamp()}',
    );
  }

  static String _trimTail(String raw) {
    var s = raw;
    while (s.isNotEmpty && '.,;:!?\'")]}>'.contains(s[s.length - 1])) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  static Future<File?> _seenFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}/$_seenName');
    } catch (_) {
      return null;
    }
  }

  static Future<void> _loadSeen() async {
    if (_loaded) return;
    _loaded = true;
    final file = await _seenFile();
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final parts = (await file.readAsString()).split('\t');
      if (parts.length < 2) return;
      _lastSig = parts[0];
      _lastAt = DateTime.fromMillisecondsSinceEpoch(
        int.tryParse(parts[1].trim()) ?? 0,
      );
    } catch (_) {}
  }

  static Future<void> _remember(String sig) async {
    final now = DateTime.now();
    _lastSig = sig;
    _lastAt = now;
    final file = await _seenFile();
    if (file == null) return;
    try {
      await file.writeAsString('$sig\t${now.millisecondsSinceEpoch}');
    } catch (_) {}
  }
}

class ShareException implements Exception {
  final String message;
  const ShareException(this.message);
  @override
  String toString() => message;
}

/// 写便笺 / 传图片 / 存剪藏。全部走现有接口，不改服务端。
class ShareSaver {
  static const String _clipTokenBuild = String.fromEnvironment('CLIP_TOKEN');
  static String? _clipToken;

  static String today([DateTime? when]) {
    final d = when ?? DateTime.now();
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  static String dateStamp([DateTime? when]) {
    final d = when ?? DateTime.now();
    return '${d.month}月${d.day}日';
  }

  /// 文件名里用的时间戳：20261125-172030。
  static String stampNow([DateTime? when]) => _stamp(when ?? DateTime.now());

  static String _stamp(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}${two(d.month)}${two(d.day)}'
        '-${two(d.hour)}${two(d.minute)}${two(d.second)}';
  }

  static String _human(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${today(d)} ${two(d.hour)}:${two(d.minute)}';
  }

  /// 文件名只留安全字符（服务端还会再洗一遍）。
  static String _safeName(String raw, String fallback) {
    var s = raw
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'^[.\s]+'), '');
    if (s.isEmpty) s = fallback;
    if (s.length > 40) s = s.substring(0, 40);
    return s;
  }

  /// 传一个**文件**进收藏夹：流式发送 + 进度回调，几百 MB 的视频也不吃内存。
  /// 服务端自己起缩略图、重名加 -1。
  static Future<Map<String, dynamic>> uploadFileToVault(
    File file, {
    required String name,
    void Function(double progress)? onProgress,
    Duration timeout = const Duration(minutes: 20),
  }) async {
    final length = await file.length();
    if (length <= 0) throw const ShareException('文件是空的');
    final uri = Uri.parse(
      '${kBaseUrl}api/vault/upload?name=${Uri.encodeQueryComponent(name)}',
    );
    final request = http.StreamedRequest('POST', uri)
      ..headers['Content-Type'] = 'application/octet-stream'
      ..contentLength = length;
    final responseFuture = request.send();
    var sent = 0;
    final body = file.openRead().map((chunk) {
      sent += chunk.length;
      onProgress?.call((sent / length).clamp(0.0, 1.0));
      return chunk;
    });
    try {
      await request.sink.addStream(body);
      await request.sink.close();
      final res = await responseFuture.timeout(timeout);
      final text = await res.stream.bytesToString();
      final payload = decodeJsonText(text);
      if (res.statusCode < 200 ||
          res.statusCode >= 300 ||
          payload['ok'] != true) {
        throw ShareException(
          '${payload['error'] ?? '没传上收藏夹（${res.statusCode}）'}',
        );
      }
      return payload;
    } on ShareException {
      rethrow;
    } catch (e) {
      try {
        await request.sink.close();
      } catch (_) {}
      throw ShareException(friendly(e));
    }
  }

  /// 传一个文件进收藏夹（原始字节，服务端自己起缩略图、重名加 -1）。
  static Future<Map<String, dynamic>> uploadToVault({
    required String name,
    required List<int> bytes,
    String contentType = 'application/octet-stream',
    Duration timeout = const Duration(seconds: 600),
  }) async {
    if (bytes.isEmpty) throw const ShareException('内容是空的');
    late final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse(
              '${kBaseUrl}api/vault/upload?name=${Uri.encodeQueryComponent(name)}',
            ),
            headers: <String, String>{'Content-Type': contentType},
            body: bytes,
          )
          .timeout(timeout);
    } catch (e) {
      throw ShareException(friendly(e));
    }
    final payload = _decode(res);
    if (res.statusCode < 200 ||
        res.statusCode >= 300 ||
        payload['ok'] != true) {
      throw ShareException(
        '${payload['error'] ?? '没传上收藏夹（${res.statusCode}）'}',
      );
    }
    return payload;
  }

  /// 分享过来的文字 / 链接：写成「分享-<时间>-<标题>.md」传进收藏夹。
  ///
  /// 服务端认这个前缀：正文里有一行网址就自己去抓原网页（B 站会下视频），
  /// 抓到了把这篇 md 换成剪藏，抓不到就留成待读——不用她自己去抠链接。
  static Future<Map<String, dynamic>> saveSharedText({
    required String title,
    required String body,
    String subject = '',
    DateTime? when,
  }) async {
    final d = when ?? DateTime.now();
    final head = title.trim().isEmpty
        ? clipTitleFor(subject, body)
        : title.trim();
    final name = '分享-${_stamp(d)}-${_safeName(head, '内容')}.md';
    final buf = StringBuffer()
      ..writeln('# $head')
      ..writeln()
      ..writeln(body.trim())
      ..writeln()
      ..writeln('---')
      ..writeln('来源：手机分享 · ${_human(d)}');
    if (subject.trim().isNotEmpty && subject.trim() != head) {
      buf.writeln('原标题：${subject.trim()}');
    }
    return uploadToVault(
      name: name,
      bytes: utf8.encode(buf.toString()),
      contentType: 'text/markdown; charset=utf-8',
    );
  }

  /// 存剪藏。html 由调用方给；文本分享时拼一份最小的文章页。
  static Future<Map<String, dynamic>> clip({
    required String url,
    required String title,
    required String html,
  }) async {
    final token = await _ensureClipToken();
    final uri = Uri.parse(
      '${kBaseUrl}api/vault/cliphtml?t=${Uri.encodeQueryComponent(token)}',
    );
    late final http.Response res;
    try {
      res = await http
          .post(
            uri,
            headers: <String, String>{'Content-Type': 'application/json'},
            body: jsonEncode(<String, String>{
              'url': url,
              'title': title,
              'html': html,
            }),
          )
          .timeout(const Duration(seconds: 90));
    } catch (e) {
      throw ShareException(friendly(e));
    }
    final body = _decode(res);
    if (body['ok'] != true) {
      throw ShareException('${body['error'] ?? '剪藏没存上（${res.statusCode}）'}');
    }
    return body;
  }

  static Future<String> _ensureClipToken() async {
    if (_clipTokenBuild.isNotEmpty) return _clipTokenBuild;
    if (_clipToken != null) return _clipToken!;
    try {
      final res = await http
          .get(Uri.parse('${kBaseUrl}api/vault/cliptoken'))
          .timeout(const Duration(seconds: 12));
      final body = _decode(res);
      final token = '${body['token'] ?? ''}';
      if (token.isNotEmpty) {
        _clipToken = token;
        return token;
      }
    } catch (_) {}
    throw const ShareException('拿不到剪藏钥匙，看看手机连上手帐没有');
  }

  static Map<String, dynamic> _decode(http.Response res) {
    try {
      return decodeJsonText(utf8.decode(res.bodyBytes));
    } catch (_) {
      return const {};
    }
  }

  /// 服务端返回的 JSON 文本 → Map；解不出就当空，不抛。
  ///
  /// 别用 `http.Response(text, code)` 再交给 [_decode]：那个构造函数会按
  /// text/* 的默认 charset（latin1）重新编码字符串，而返回体里有中文路径
  /// （`/home/yao/灯芯/日常/收藏夹/…`），编码不了就抛
  /// `Invalid argument (string): Contains invalid characters`——上传其实已经成功，
  /// 界面上却报错（v0.14.4 之前视频/PDF 全都这样）。
  static Map<String, dynamic> decodeJsonText(String text) {
    try {
      final data = jsonDecode(text);
      if (data is Map) return data.cast<String, dynamic>();
    } catch (_) {}
    return const {};
  }

  /// 存进收藏夹之后，把落盘的绝对路径直接放进剪贴板——分享完就能去
  /// 别的地方粘贴，不用再进收藏页点一次「复制」（她提的就是省这一下）。
  ///
  /// 多条（多张图 / 多个文件）一行一条。返回真写进去的条数；
  /// 剪贴板不可用时返回 0，调用方据此说「路径已复制」还是「没复制上」。
  static Future<int> copyVaultPaths(Iterable<String> paths) async {
    final text = vaultClipboardText(paths);
    if (text.isEmpty) return 0;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {
      return 0;
    }
    return text.split('\n').length;
  }

  /// 剪贴板里放什么：去掉空行、去掉重复，一行一条路径。
  static String vaultClipboardText(Iterable<String> paths) {
    final seen = <String>{};
    final lines = <String>[];
    for (final raw in paths) {
      final path = raw.trim();
      if (path.isEmpty || !seen.add(path)) continue;
      lines.add(path);
    }
    return lines.join('\n');
  }

  static String friendly(Object e) {
    final s = e.toString();
    if (e is ShareException) return s;
    if (s.contains('SocketException') || s.contains('Handshake')) {
      return '连不上电脑那台手帐服务';
    }
    if (s.contains('TimeoutException')) return '等太久了，网络有点慢';
    return s.replaceFirst('Exception: ', '');
  }

  static String clipTitleFor(String title, String text) {
    final t = title.trim();
    if (t.isNotEmpty) return t;
    final first = text
        .split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    if (first.isEmpty) return '分享 · ${dateStamp()}';
    if (first.startsWith('http')) return '链接 · ${dateStamp()}';
    return first.length <= 24 ? first : first.substring(0, 24);
  }
}

// ---------------- WebView 的 DeskPage 桥 ----------------

/// 网页里可以调：
///   DeskPage.share(text)
///   DeskPage.share(title, text, url)
///   DeskPage.save(url, title, html)
///   DeskPage.ask(text, title)
///
/// webview_flutter 注入的 DeskPage 只有 postMessage，这里在页面加载完后补四个
/// 同名函数，网页就当普通 JS 方法用，不用管底下是通道。
const String _deskShim = r'''
(function(){
  if (!window.DeskPage || window.DeskPage.__lightwick) return;
  var post = window.DeskPage.postMessage.bind(window.DeskPage);
  window.DeskPage.share = function(){
    var a = Array.prototype.slice.call(arguments);
    var p = {fn: 'share'};
    if (a.length === 1) {
      p.text = String(a[0] == null ? '' : a[0]);
    } else {
      p.title = String(a[0] == null ? '' : a[0]);
      p.text = String(a[1] == null ? '' : a[1]);
      p.url = a[2] == null ? '' : String(a[2]);
    }
    post(JSON.stringify(p));
  };
  window.DeskPage.save = function(url, title, html){
    post(JSON.stringify({
      fn: 'save',
      url: String(url == null ? '' : url),
      title: String(title == null ? '' : title),
      html: String(html == null ? '' : html)
    }));
  };
  window.DeskPage.ask = function(text, title){
    post(JSON.stringify({
      fn: 'ask',
      text: String(text == null ? '' : text),
      title: String(title == null ? '' : title)
    }));
  };
  window.DeskPage.__lightwick = true;
})();
''';

/// 在 initState、loadRequest 之前接上通道。context 用 State 自己的即可。
void wireDeskBridge(WebViewController web, BuildContext context) {
  web.addJavaScriptChannel(
    'DeskPage',
    onMessageReceived: (message) {
      unawaited(_handleDeskMessage(message.message, context));
    },
  );
}

/// onPageFinished 时补 share/save 两个方法。每页都要，否则换页就断。
Future<void> injectDeskShim(WebViewController web) async {
  try {
    await web.runJavaScript(_deskShim);
  } catch (_) {}
}

Future<void> _handleDeskMessage(String raw, BuildContext context) async {
  dynamic data;
  try {
    data = jsonDecode(raw);
  } catch (_) {
    data = <String, dynamic>{'fn': 'share', 'text': raw};
  }
  if (data is! Map) return;
  final fn = '${data['fn'] ?? 'share'}';

  if (fn == 'share') {
    final text = '${data['text'] ?? ''}'.trim();
    final title = '${data['title'] ?? ''}'.trim();
    final url = '${data['url'] ?? ''}'.trim();
    if (text.isEmpty && url.isEmpty) return;
    final ok = await ShareInbox.shareText(
      title: title.isEmpty ? null : title,
      text: text.isEmpty ? url : text,
      url: url.isEmpty ? null : url,
    );
    if (!ok && context.mounted) {
      showShellToast(context, '没打开分享面板', error: true);
    }
    return;
  }

  if (fn == 'save') {
    final url = '${data['url'] ?? ''}'.trim();
    final title = '${data['title'] ?? ''}'.trim();
    final html = '${data['html'] ?? ''}';
    if (url.isEmpty || html.length < 200) {
      if (context.mounted) {
        showShellToast(context, '页面还没加载完，存不了', error: true);
      }
      return;
    }
    try {
      final res = await ShareSaver.clip(url: url, title: title, html: html);
      if (context.mounted) {
        final name = '${res['name'] ?? ''}';
        showShellToast(context, name.isEmpty ? '已存进收藏夹' : '已存进收藏夹 · $name');
      }
    } catch (e) {
      if (context.mounted) {
        showShellToast(context, '没存上：${ShareSaver.friendly(e)}', error: true);
      }
    }
    return;
  }

  // 面板上的固定流程：把话术递进小助手，开机后当第一条消息发出去。
  if (fn == 'ask') {
    final text = '${data['text'] ?? ''}'.trim();
    final title = '${data['title'] ?? ''}'.trim();
    if (text.isEmpty || !context.mounted) return;
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        builder: (_) => AgentPage(
          initialPrompt: text,
          initialTitle: title.isEmpty ? null : title,
          pollInbox: true,
        ),
      ),
    );
  }
}

// ---------------- 轻提示 ----------------

OverlayEntry? _toastEntry;
Timer? _toastTimer;

/// 深色小卡片，浮在内容上方，2.6 秒自己走。分享相关的反馈都用它，
/// 不另造一套系统 Toast。
void showShellToast(
  BuildContext context,
  String message, {
  bool error = false,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _toastTimer?.cancel();
  _toastEntry?.remove();
  _toastEntry = null;

  final entry = OverlayEntry(
    builder: (ctx) {
      final t = Tokens.of(ctx);
      return Positioned(
        left: 24,
        right: 24,
        bottom: 104,
        child: IgnorePointer(
          child: Center(
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
              decoration: BoxDecoration(
                color: const Color(0xF226222D),
                borderRadius: BorderRadius.circular(R.lg),
                border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    error
                        ? Icons.error_outline_rounded
                        : Icons.check_circle_outline_rounded,
                    size: 16,
                    color: error ? const Color(0xFFE2A59A) : t.rose,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: Color(0xFFF1EDF6),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  _toastEntry = entry;
  overlay.insert(entry);
  _toastTimer = Timer(const Duration(milliseconds: 2600), () {
    if (_toastEntry == entry) {
      entry.remove();
      _toastEntry = null;
    }
  });
}
