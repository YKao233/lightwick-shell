import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// 一条没画掉的待办，来自内核的 `GET /api/todos`。
///
/// `dueDate` 是内核认出来的日期（yyyy-MM-dd），认不出就是 null；
/// `overdue` / `today` 也是内核按「现在」算好的，App 不再自己猜。
class TodoItem {
  final String id;
  final String text;
  final String due;
  final String? dueDate;
  final bool overdue;
  final bool today;
  final String created;

  const TodoItem({
    required this.id,
    required this.text,
    this.due = '',
    this.dueDate,
    this.overdue = false,
    this.today = false,
    this.created = '',
  });

  static TodoItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] as String? ?? '').trim();
    final text = (raw['text'] as String? ?? '').trim();
    if (id.isEmpty || text.isEmpty) return null;
    final date = (raw['dueDate'] as String? ?? '').trim();
    return TodoItem(
      id: id,
      text: text,
      due: (raw['due'] as String? ?? '').trim(),
      dueDate: date.isEmpty ? null : date,
      overdue: raw['overdue'] == true,
      today: raw['today'] == true,
      created: (raw['created'] as String? ?? '').trim(),
    );
  }
}

/// 首页那一岗待办的汇总：总数 + 逾期/今天各几件 + 前 100 条。
class TodoSummary {
  final int count;
  final int overdue;
  final int today;
  final List<TodoItem> items;

  const TodoSummary({
    this.count = 0,
    this.overdue = 0,
    this.today = 0,
    this.items = const [],
  });

  static TodoSummary? fromJson(Object? body) {
    if (body is! Map) return null;
    final rows = body['items'];
    if (rows is! List) return null;
    return TodoSummary(
      count: (body['count'] as num?)?.toInt() ?? rows.length,
      overdue: (body['overdue'] as num?)?.toInt() ?? 0,
      today: (body['today'] as num?)?.toInt() ?? 0,
      items: [
        for (final row in rows)
          if (TodoItem.fromJson(row) case final item?) item,
      ],
    );
  }
}

/// 待办的小客户端。失败返回 null（不是空表）：
/// 「取不到」和「今天没有待办」在首页上得分开画。
class TodoClient {
  final String baseUrl;
  final String token;
  final http.Client _client;

  TodoClient({required this.baseUrl, required this.token, http.Client? client})
    : _client = client ?? http.Client();

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'Cookie': 'harness_panel=$token',
  };

  Future<TodoSummary?> fetch() async {
    try {
      final uri = Uri.parse(
        '${baseUrl.replaceAll(RegExp(r'/+$'), '')}/api/core/todos',
      );
      final res = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      return TodoSummary.fromJson(jsonDecode(utf8.decode(res.bodyBytes)));
    } catch (_) {
      return null;
    }
  }

  void close() => _client.close();
}
