import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lightwick_shell/agent/memory_client.dart';
import 'package:lightwick_shell/agent/memory_sheet.dart';

/// 「记着的事」那层：能列出来，能删掉一条。
void main() {
  testWidgets('列得出来，删完就少一条', (tester) async {
    var facts = <Map<String, String>>[
      {'id': 'm1', 'text': '她怕冷，空调开到 26 度', 'kind': 'preference'},
      {'id': 'm2', 'text': '她现在养的猫叫麻薯', 'kind': 'person'},
    ];
    final client = MemoryClient(
      baseUrl: 'http://example.test/',
      token: 'k',
      client: MockClient((req) async {
        if (req.url.path.endsWith('/api/memory/forget')) {
          final body = jsonDecode(req.body) as Map;
          facts = facts.where((f) => f['id'] != body['id']).toList();
          return http.Response.bytes(utf8.encode('{"ok": true}'), 200,
              headers: {'Content-Type': 'application/json; charset=utf-8'});
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({'ok': true, 'facts': facts})),
          200,
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: TextButton(
              onPressed: () => showMemorySheet(ctx, client: client),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('记着的事'), findsOneWidget);
    expect(find.text('她怕冷，空调开到 26 度'), findsOneWidget);
    expect(find.text('她现在养的猫叫麻薯'), findsOneWidget);
    expect(find.text('她的偏好'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();

    expect(find.text('她怕冷，空调开到 26 度'), findsNothing);
    expect(find.text('她现在养的猫叫麻薯'), findsOneWidget);
  });

  testWidgets('一条都没有时给句话，不摆空表格', (tester) async {
    final client = MemoryClient(
      baseUrl: 'http://example.test/',
      token: '',
      client: MockClient((req) async => http.Response.bytes(
            utf8.encode('{"ok": true, "facts": []}'),
            200,
            headers: {'Content-Type': 'application/json; charset=utf-8'},
          )),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showMemorySheet(ctx, client: client),
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.textContaining('还没记下什么'), findsOneWidget);
  });

  testWidgets('删掉的收在下面，能放回来', (tester) async {
    var facts = <Map<String, dynamic>>[
      {'id': 'm1', 'text': '她怕冷，空调开到 26 度', 'kind': 'preference', 'status': 'active'},
      {'id': 'm2', 'text': '她在备婚', 'kind': 'plan', 'status': 'dropped'},
    ];
    final client = MemoryClient(
      baseUrl: 'http://example.test/',
      token: 'k',
      client: MockClient((req) async {
        if (req.url.path.endsWith('/api/memory/restore')) {
          final body = jsonDecode(req.body) as Map;
          facts = [
            for (final f in facts)
              if (f['id'] == body['id']) {...f, 'status': 'active'} else f
          ];
          return http.Response.bytes(utf8.encode('{"ok": true}'), 200,
              headers: {'Content-Type': 'application/json; charset=utf-8'});
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({'ok': true, 'facts': facts})), 200,
          headers: {'Content-Type': 'application/json; charset=utf-8'});
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showMemorySheet(ctx, client: client),
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('她在备婚'), findsNothing);
    await tester.tap(find.text('删掉的（1）'));
    await tester.pumpAndSettle();
    expect(find.text('她在备婚'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.restore));
    await tester.pumpAndSettle();
    expect(find.text('她在备婚'), findsOneWidget);
    expect(find.text('她的安排'), findsOneWidget);
  });

  testWidgets('点历史能看到改过什么', (tester) async {
    final client = MemoryClient(
      baseUrl: 'http://example.test/',
      token: 'k',
      client: MockClient((req) async {
        if (req.url.path.endsWith('/api/memory/history')) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'ok': true,
              'item': {
                'text': '她怕冷，空调开到 26 度',
                'status': 'active',
                'versions': [
                  {'action': 'superseded', 'at': '2026-11-28T10:00:00',
                   'text': '她怕冷'},
                ],
              },
            })),
            200,
            headers: {'Content-Type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({'ok': true, 'facts': [
            {'id': 'm1', 'text': '她怕冷，空调开到 26 度', 'kind': 'preference'},
          ]})),
          200,
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showMemorySheet(ctx, client: client),
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.history));
    await tester.pumpAndSettle();

    expect(find.text('这条是怎么变的'), findsOneWidget);
    expect(find.textContaining('换了新说法'), findsOneWidget);
    expect(find.text('她怕冷'), findsOneWidget);
  });

  testWidgets('钉住一条，钉住的那条带星', (tester) async {
    var pinned = false;
    final client = MemoryClient(
      baseUrl: 'http://example.test/',
      token: 'k',
      client: MockClient((req) async {
        if (req.url.path.endsWith('/api/memory/pin')) {
          final body = jsonDecode(req.body) as Map;
          pinned = body['on'] == true;
          return http.Response.bytes(utf8.encode('{"ok": true}'), 200,
              headers: {'Content-Type': 'application/json; charset=utf-8'});
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'ok': true,
            'facts': [
              {'id': 'm1', 'text': '她怕冷', 'kind': 'preference', 'pinned': pinned},
            ],
          })),
          200,
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showMemorySheet(ctx, client: client),
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.push_pin_outlined), findsOneWidget);
    await tester.tap(find.byIcon(Icons.push_pin_outlined));
    await tester.pumpAndSettle();

    expect(pinned, isTrue);
    expect(find.textContaining('★'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin), findsOneWidget);
  });

  testWidgets('按话题搜：只回命中的那条', (tester) async {
    final client = MemoryClient(
      baseUrl: 'http://example.test/',
      token: 'k',
      client: MockClient((req) async {
        if (req.url.path.endsWith('/api/memory/search')) {
          final q = req.url.queryParameters['q'] ?? '';
          final hits = q.contains('股票')
              ? [
                  {'id': 'm9', 'text': '她在盯 600519 的复盘', 'kind': 'plan'},
                ]
              : <Map<String, dynamic>>[];
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'ok': true,
              'facts': hits,
              'pinned': [],
              'notes': q.contains('股票')
                  ? [
                      {'date': 'today', 'text': '股票复盘推到明早'},
                    ]
                  : [],
            })),
            200,
            headers: {'Content-Type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'ok': true,
            'facts': [
              {'id': 'm1', 'text': '她怕冷', 'kind': 'preference'},
            ],
          })),
          200,
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showMemorySheet(ctx, client: client),
            child: const Text('打开'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '股票');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text('她在盯 600519 的复盘'), findsOneWidget);
    expect(find.text('她怕冷'), findsNothing);
    expect(find.text('日记里也提到'), findsOneWidget);
    expect(find.textContaining('股票复盘推到明早'), findsOneWidget);
  });
}
