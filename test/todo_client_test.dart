import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lightwick_shell/todo_client.dart';

void main() {
  test('待办汇总：逾期/今天/日期都按内核给的来', () async {
    final client = TodoClient(
      baseUrl: 'http://example.test/',
      token: 't',
      client: MockClient((req) async {
        expect(req.url.path, '/api/core/todos');
        expect(req.headers['Cookie'], 'harness_panel=t');
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'count': 3,
              'overdue': 1,
              'today': 1,
              'items': [
                {
                  'id': 'a',
                  'text': '交水费',
                  'due': '昨天',
                  'dueDate': '2026-12-04',
                  'overdue': true,
                  'today': false,
                  'created': '2026-12-01',
                },
                {
                  'id': 'b',
                  'text': '拿快递',
                  'due': '今天',
                  'dueDate': '2026-12-05',
                  'overdue': false,
                  'today': true,
                  'created': '2026-12-05',
                },
                {'id': 'c', 'text': '看那本书'},
              ],
            }),
          ),
          200,
        );
      }),
    );
    addTearDown(client.close);
    final summary = await client.fetch();
    expect(summary, isNotNull);
    expect(summary!.count, 3);
    expect(summary.overdue, 1);
    expect(summary.today, 1);
    expect(summary.items.map((e) => e.text), ['交水费', '拿快递', '看那本书']);
    expect(summary.items.first.overdue, isTrue);
    expect(summary.items.first.dueDate, '2026-12-04');
    expect(summary.items.last.dueDate, isNull);
  });

  test('取不到时返回 null，不冒充「没有待办」', () async {
    final down = TodoClient(
      baseUrl: 'http://example.test',
      token: 't',
      client: MockClient((_) async => http.Response('nope', 502)),
    );
    addTearDown(down.close);
    expect(await down.fetch(), isNull);

    final broken = TodoClient(
      baseUrl: 'http://example.test',
      token: 't',
      client: MockClient((_) async => http.Response('{', 200)),
    );
    addTearDown(broken.close);
    expect(await broken.fetch(), isNull);
  });
}
