import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// 和电脑上那个记忆库说话的小客户端。
///
/// 两件事：发话前捞几条相关的垫进去（[recall]），聊完把这轮报上去让人家自己抽
/// （[reportTurn]）。两个都做成「失败就当没有」——记忆是好东西，但不能因为它
/// 没网、服务没开，就把聊天卡住。
/// 一条记忆：她说过的一件事。kind 只用来分组显示，别在界面上说成「参数」。
class MemoryFact {
  final String id;
  final String text;
  final String kind;
  final String source;
  final String status;
  final bool pinned;

  const MemoryFact({
    required this.id,
    required this.text,
    this.kind = 'fact',
    this.source = '',
    this.status = 'active',
    this.pinned = false,
  });

  bool get dropped => status == 'dropped';
}

/// 日记里提到这个关键词的一行（搜事实搜不到时，翻日记还有用）。
class MemoryNote {
  final String date;
  final String text;

  const MemoryNote({required this.date, required this.text});
}

/// 一条记忆的旧版本：她改口之前是什么说法、什么时候删的、又什么时候放回来。
class MemoryVersion {
  final String action;
  final String at;
  final String text;

  const MemoryVersion({required this.action, required this.at, this.text = ''});
}

class MemoryHistory {
  final String text;
  final String status;
  final List<MemoryVersion> versions;

  const MemoryHistory({
    required this.text,
    required this.status,
    this.versions = const [],
  });
}

class MemoryClient {
  final String baseUrl;
  final String token;
  final http.Client _client;

  MemoryClient({
    required this.baseUrl,
    required this.token,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> get _headers => {
    if (token.isNotEmpty) 'Cookie': 'harness_panel=$token',
    'Cache-Control': 'no-cache',
  };

  String get _base => baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';

  /// 她这句话跟以前说过的哪些事有关。最多 6 条，超时就当没有。
  Future<List<String>> recall(String query, {Duration timeout = const Duration(seconds: 4)}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      final uri = Uri.parse('${_base}api/memory/recall').replace(queryParameters: {
        'q': q,
        'limit': '6',
      });
      final res = await _client.get(uri, headers: _headers).timeout(timeout);
      if (res.statusCode != 200) return const [];
      final data = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final facts = (data is Map ? data['facts'] : null) as List? ?? const [];
      return [
        for (final f in facts)
          if (f is Map && (f['text'] ?? '').toString().trim().isNotEmpty)
            (f['text']).toString().trim(),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// 记着的那一本：事实 / 今天 / 本周 / 长期，四栏拼好的一整段。
  /// 读不到就给空串，小助手照常聊，只是少了这层上下文。
  Future<String> block({Duration timeout = const Duration(seconds: 5)}) async {
    try {
      final res = await _client
          .get(Uri.parse('${_base}api/memory/block'), headers: _headers)
          .timeout(timeout);
      if (res.statusCode != 200) return '';
      final data = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final text = (data is Map ? data['block'] : null)?.toString().trim() ?? '';
      return text;
    } catch (_) {
      return '';
    }
  }

  /// 她记着的事，一条一条。读不到就给空表——那层页面自己会说「还没记下什么」。
  Future<List<MemoryFact>> list({int limit = 200, bool includeDropped = false}) async {
    try {
      final uri = Uri.parse('${_base}api/memory/list').replace(queryParameters: {
        'limit': '$limit',
        if (includeDropped) 'dropped': '1',
      });
      final res = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return const [];
      final data = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final facts = (data is Map ? data['facts'] : null) as List? ?? const [];
      return [
        for (final f in facts)
          if (f is Map && (f['text'] ?? '').toString().trim().isNotEmpty)
            MemoryFact(
              id: (f['id'] ?? '').toString(),
              text: f['text'].toString().trim(),
              kind: (f['kind'] ?? 'fact').toString(),
              source: (f['source'] ?? '').toString(),
              status: (f['status'] ?? 'active').toString(),
              pinned: f['pinned'] == true,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// 钉住 / 取消钉住。钉住的那几条会一直出现在小助手眼前，不靠相似度捞。
  Future<bool> pin(String id, bool on) async {
    try {
      final res = await _client
          .post(
            Uri.parse('${_base}api/memory/pin'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode({'id': id, 'on': on}),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return false;
      final data = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      return data is Map && data['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  /// 按话题找记忆：检索用的那条路，命中才回，不按时间排。
  Future<List<MemoryFact>> search(String query, {int limit = 30}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      final uri = Uri.parse('${_base}api/memory/search').replace(queryParameters: {
        'q': q,
        'limit': '$limit',
      });
      final res = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return const [];
      final data = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final facts = (data is Map ? data['facts'] : null) as List? ?? const [];
      return [
        for (final f in facts)
          if (f is Map && (f['text'] ?? '').toString().trim().isNotEmpty)
            MemoryFact(
              id: (f['id'] ?? '').toString(),
              text: f['text'].toString().trim(),
              kind: (f['kind'] ?? 'fact').toString(),
              source: (f['source'] ?? '').toString(),
              status: (f['status'] ?? 'active').toString(),
              pinned: f['pinned'] == true,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// 日记里提到这句话的行（today / week / longterm / 最近 14 天的 daily）。
  Future<List<MemoryNote>> searchNotes(String query, {int limit = 8}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      final uri = Uri.parse('${_base}api/memory/search').replace(queryParameters: {
        'q': q,
        'limit': '$limit',
      });
      final res = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return const [];
      final data = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final notes = (data is Map ? data['notes'] : null) as List? ?? const [];
      return [
        for (final n in notes)
          if (n is Map && (n['text'] ?? '').toString().trim().isNotEmpty)
            MemoryNote(
              date: (n['date'] ?? '').toString(),
              text: n['text'].toString().trim(),
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// 删掉一条。删成功才返回 true，页面据此刷新。
  Future<bool> forget(String id) async {
    if (id.isEmpty) return false;
    try {
      final res = await _client
          .post(
            Uri.parse('${_base}api/memory/forget'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode({'id': id}),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return false;
      final data = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      return data is Map && data['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  /// 把删掉的那条放回来。
  Future<bool> restore(String id) async {
    if (id.isEmpty) return false;
    try {
      final res = await _client
          .post(
            Uri.parse('${_base}api/memory/restore'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode({'id': id}),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return false;
      final data = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      return data is Map && data['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  /// 这条记忆的来龙去脉：改过几次、删过没有。
  Future<MemoryHistory?> history(String id) async {
    if (id.isEmpty) return null;
    try {
      final uri = Uri.parse('${_base}api/memory/history')
          .replace(queryParameters: {'id': id});
      final res = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
      final item = data is Map ? data['item'] : null;
      if (item is! Map) return null;
      final versions = (item['versions'] as List?) ?? const [];
      return MemoryHistory(
        text: (item['text'] ?? '').toString(),
        status: (item['status'] ?? 'active').toString(),
        versions: [
          for (final v in versions)
            if (v is Map)
              MemoryVersion(
                action: (v['action'] ?? '').toString(),
                at: (v['at'] ?? '').toString(),
                text: (v['text'] ?? '').toString(),
              ),
        ],
      );
    } catch (_) {
      return null;
    }
  }

  /// 把这轮对话报给服务端，它在后台抽值得记的。不等它、也不看结果。
  /// 一串对话收尾时叫一声：服务端会补最终摘要、再编一次今天。
  Future<void> sessionEnd(String sid) async {
    if (sid.trim().isEmpty) return;
    try {
      await _client
          .post(
            Uri.parse('${_base}api/memory/session-end'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode({'sid': sid}),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // 收尾失败不影响她正在做的事。
    }
  }

  Future<void> reportTurn(String user, String assistant, {String sid = ''}) async {
    final u = user.trim();
    final a = assistant.trim();
    if (u.isEmpty || a.isEmpty) return;
    try {
      await _client
          .post(
            Uri.parse('${_base}api/memory/turn'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode({
              'user': u,
              'assistant': a,
              if (sid.isNotEmpty) 'sid': sid,
            }),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      // 报不上去就算了，下一轮再抽。
    }
  }
}
