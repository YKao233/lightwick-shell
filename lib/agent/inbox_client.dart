import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// 一条「小花想跟你说一句」。
///
/// 不是聊天回复：它是内核巡检时看到她有到期待办，主动写进收件箱的一句话。
/// App 只在前台来取；取到不立刻算读过，她点开才标已读。
class InboxNudge {
  final String id;
  final String text;
  final String at;

  const InboxNudge({required this.id, required this.text, this.at = ''});

  static InboxNudge? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] as String? ?? '').trim();
    final text = (raw['text'] as String? ?? '').trim();
    if (id.isEmpty || text.isEmpty) return null;
    return InboxNudge(
      id: id,
      text: text,
      at: (raw['at'] as String? ?? '').trim(),
    );
  }
}

/// 收件箱的小客户端：取未读、标已读。
///
/// 两个都做成「失败就当没有」——巡检是锦上添花，不能因为它没网就把聊天卡住。
class InboxClient {
  final String baseUrl;
  final String token;
  final http.Client _client;

  InboxClient({
    required this.baseUrl,
    required this.token,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Cookie': 'harness_panel=$token',
      };

  Future<List<InboxNudge>> fetch({String after = ''}) async {
    try {
      final uri = Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/api/core/inbox')
          .replace(queryParameters: after.isEmpty ? null : {'after': after});
      final res = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [];
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      final rows = body is Map ? body['items'] : null;
      if (rows is! List) return const [];
      return [
        for (final row in rows)
          if (InboxNudge.fromJson(row) case final nudge?) nudge,
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<bool> markRead(String id) async {
    if (id.isEmpty) return false;
    try {
      final uri = Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/api/core/inbox/read');
      final res = await _client
          .post(uri, headers: _headers, body: jsonEncode({'id': id}))
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  void close() => _client.close();
}
