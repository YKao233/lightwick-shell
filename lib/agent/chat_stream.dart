import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api.dart';

class ChatStreamError implements Exception {
  final String message;
  const ChatStreamError(this.message);
  @override
  String toString() => message;
}

/// 纯聊天那一档的回复。
///
/// 不带工具的档（GPT / Claude / 或者以后配的别的）不在手机上跑 agent 循环，
/// 直接把整段对话交给服务端的 `/api/chat`：那边已经适配了 OpenAI、Anthropic
/// 和 ChatGPT 网页登录三种上游，还管着额度、系统提示词和记忆。手机这边只负责
/// 把 `data:` 一行行拆开，边收边画。
///
/// 返回说完整了的那段话。
Future<String> streamProfileChat({
  required String profileKey,
  required List<Map<String, String>> messages,
  required void Function(String text) onDelta,
  void Function(String label)? onTool,
  http.Client? client,
}) async {
  final own = client == null;
  final c = client ?? http.Client();
  final base = kBaseUrl.endsWith('/') ? kBaseUrl : '$kBaseUrl/';
  final req = http.Request('POST', Uri.parse('${base}api/chat'));
  req.headers['Content-Type'] = 'application/json; charset=utf-8';
  req.headers['Accept'] = 'text/event-stream';
  if (kPanelKey.isNotEmpty) req.headers['Cookie'] = 'harness_panel=$kPanelKey';
  req.body = jsonEncode({
    'profile': profileKey,
    'mode': 'chat',
    'messages': messages,
  });

  final answer = StringBuffer();
  var finished = false;
  String? failure;

  try {
    final res = await c.send(req).timeout(const Duration(seconds: 60));
    if (res.statusCode != 200) {
      var detail = '服务回了 ${res.statusCode}';
      try {
        final raw = await res.stream.bytesToString();
        final body = jsonDecode(raw);
        if (body is Map) {
          detail = (body['detail'] ?? body['error'] ?? detail).toString();
        }
      } catch (_) {}
      throw ChatStreamError(detail);
    }

    var tail = '';
    await for (final piece
        in res.stream.transform(utf8.decoder).timeout(const Duration(seconds: 180))) {
      tail += piece;
      while (true) {
        final cut = tail.indexOf('\n');
        if (cut < 0) break;
        final line = tail.substring(0, cut).trim();
        tail = tail.substring(cut + 1);
        if (line.isEmpty || !line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty) continue;
        Object? parsed;
        try {
          parsed = jsonDecode(payload);
        } catch (_) {
          continue;
        }
        if (parsed is! Map) continue;
        final t = parsed['t'];
        if (t is String && t.isNotEmpty) {
          answer.write(t);
          onDelta(t);
        }
        final tool = parsed['tool'];
        if (tool is Map) {
          final name = (tool['name'] ?? '').toString();
          final done = tool['done'] == 1;
          if (name.isNotEmpty && done && onTool != null) onTool(_toolLabel(name, tool['args']));
        }
        if (parsed['err'] != null) failure = parsed['err'].toString();
        if (parsed['done'] == 1) finished = true;
      }
    }
    if (failure != null && answer.isEmpty) throw ChatStreamError(failure);
    if (failure != null && answer.isNotEmpty) {
      // 说了半截断掉：把原因缀在后面，别让它像是正常结束。
      final note = '\n\n（后面断了：$failure）';
      answer.write(note);
      onDelta(note);
    }
    if (!finished && answer.isEmpty) {
      throw const ChatStreamError('没收到回复，再问一次试试');
    }
    return answer.toString();
  } finally {
    if (own) c.close();
  }
}

/// 服务端工具名 → 手机上看懂的一句话。
String _toolLabel(String name, Object? args) {
  String arg(String key) {
    if (args is Map) return (args[key] ?? '').toString();
    return '';
  }

  switch (name) {
    case 'list_notes':
      return '翻最近 ${arg('days').isEmpty ? '7' : arg('days')} 天的便笺';
    case 'read_note':
      return '读一篇便笺';
    case 'search':
      return '搜「${arg('q')}」';
    case 'list_reports':
      return '看报告目录';
    case 'web_search':
      return '搜网上「${arg('q')}」';
    case 'read_file':
      final path = arg('path');
      return path.isEmpty ? '看工作区文件' : '看 ${path.split('/').last}';
    case 'write_note':
      return '记一条便笺';
    case 'stock_query':
      final code = arg('code');
      return code.isEmpty ? '查股票总览' : '查 $code';
    case 'make_report':
      return '生成报告页';
    case 'todo':
      switch (arg('action')) {
        case 'add':
          return '加一条待办';
        case 'done':
          return '划掉一条待办';
        default:
          return '看还有什么事';
      }
    default:
      return name;
  }
}
