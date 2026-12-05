import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lightwick_shell/agent/cards.dart';
import 'package:lightwick_shell/agent/cards_view.dart';
import 'package:lightwick_shell/theme.dart';

/// 服务端 public() 那一份的真实形状（选择卡）。
Map<String, dynamic> choiceJson() => {
  'id': 'a1b2c3d4e5',
  'kind': 'choice',
  'title': '周报写成哪个方向',
  'note': '各写各的两段，剩下的我补',
  'badge': '两个方向',
  'mode': 'list',
  'confirm': '就这个',
  'hint': '点了我就接着写',
  'options': [
    {'label': '偏业务', 'hint': '给她看得懂的数字', 'tone': 'accent'},
    {'label': '偏过程', 'hint': '记录怎么想出来的', 'tone': 'olive'},
    {'label': '两段都要', 'hint': '', 'tone': ''},
  ],
};

Map<String, dynamic> freeJson() => {
  'id': 'f1e2d3c4b5',
  'kind': 'free',
  'title': '这周三件事',
  'note': '挂在便笺后面',
  'badge': '',
  'mode': 'free',
  'confirm': '',
  'hint': '',
  'options': <dynamic>[],
};

void main() {
  test('选择卡解析：选项、tone、确认文案都在', () {
    final card = HandCard.fromJson(choiceJson());
    expect(card.isChoice, isTrue);
    expect(card.hasOptions, isTrue);
    expect(card.options.length, 3);
    expect(card.options.first.label, '偏业务');
    expect(card.options.first.hint, '给她看得懂的数字');
    expect(card.confirm, '就这个');
    expect(card.badge, '两个方向');
  });

  test('自由卡解析：没有选项，kind=free', () {
    final card = HandCard.fromJson(freeJson());
    expect(card.isFree, isTrue);
    expect(card.hasOptions, isFalse);
    expect(card.options, isEmpty);
  });

  test('点选项拼回去的那句话和网页端一致', () {
    final card = HandCard.fromJson(choiceJson());
    expect(card.messageFor(card.options[0]), '周报写成哪个方向：偏业务 · 给她看得懂的数字');
    expect(card.messageFor(card.options[2]), '周报写成哪个方向：两段都要');
  });

  test('存进会话再读出来不丢东西', () {
    final card = HandCard.fromJson(choiceJson());
    final round = HandCard.fromJson(jsonDecode(jsonEncode(card.toJson())) as Map);
    expect(round.id, card.id);
    expect(round.title, card.title);
    expect(round.confirm, card.confirm);
    expect(round.options.map((o) => o.label), card.options.map((o) => o.label));
  });

  test('「不回答」和「其他回答」按服务端字段解析', () {
    final base = choiceJson()
      ..['allowSkip'] = true
      ..['allowCustom'] = true;
    final card = HandCard.fromJson(base);
    expect(card.allowSkip, isTrue);
    expect(card.allowCustom, isTrue);
    expect(card.skipMessage, '周报写成哪个方向：先不答');
    expect(card.customMessage(' 先按上周那样写 '), '周报写成哪个方向：先按上周那样写');

    final plain = HandCard.fromJson(choiceJson());
    expect(plain.allowSkip, isFalse);
    expect(plain.allowCustom, isFalse);

    // 服务端用的是下划线写法，也要认
    final snake = HandCard.fromJson(
      choiceJson()
        ..['allow_skip'] = true
        ..['allow_custom'] = true,
    );
    expect(snake.allowSkip, isTrue);
    expect(snake.allowCustom, isTrue);
  });

  testWidgets('卡上有「其他回答」时点开能写一句', (tester) async {
    String? sent;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: HandCardView(
              card: HandCard.fromJson(
                choiceJson()
                  ..['allowSkip'] = true
                  ..['allowCustom'] = true,
              ),
              baseUrl: 'http://127.0.0.1:1/',
              token: 'x',
              enableWebView: false,
              onMessage: (text) => sent = text,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('不回答'));
    await tester.pumpAndSettle();
    expect(sent, '周报写成哪个方向：先不答');

    await tester.tap(find.text('其他回答'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '先按上周那样写');
    await tester.tap(find.text('提交'));
    await tester.pumpAndSettle();
    expect(sent, '周报写成哪个方向：先按上周那样写');
  });

  test('字段缺失也不崩', () {
    final card = HandCard.fromJson({'id': 'x', 'title': '只有标题'});
    expect(card.title, '只有标题');
    expect(card.kind, 'choice');
    expect(card.options, isEmpty);
    expect(card.hasOptions, isFalse);
  });

  testWidgets('选择卡能点、点完确认键带出选项', (tester) async {
    HandCardOption? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: HandCardView(
              card: HandCard.fromJson(choiceJson()),
              baseUrl: 'http://127.0.0.1:1/',
              token: 'x',
              enableWebView: false,
              onPick: (_, option) => picked = option,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('周报写成哪个方向'), findsOneWidget);
    expect(find.text('偏业务'), findsOneWidget);
    await tester.tap(find.text('偏过程'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('就这个'));
    await tester.pumpAndSettle();
    expect(picked?.label, '偏过程');
  });

  testWidgets('历史里的卡点不动', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: HandCardView(
              card: HandCard.fromJson(choiceJson()),
              baseUrl: 'http://127.0.0.1:1/',
              token: 'x',
              answered: true,
              enableWebView: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('就这个'), findsNothing);
    await tester.tap(find.text('偏业务'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle_outline), findsNothing);
  });

  test('建卡走 POST /api/cards，服务端回什么就用什么', () async {
    final seen = <String>[];
    final client = http.Client();
    final mock = _MockClient((req) async {
      seen.add('${req.method} ${req.url.path}');
      return http.Response.bytes(
        utf8.encode(jsonEncode({'ok': true, 'card': choiceJson()})),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final cards = CardClient(
      baseUrl: 'http://127.0.0.1:8799',
      token: 'tok',
      client: mock,
    );
    final card = await cards.create(
      title: '周报写成哪个方向',
      options: const [HandCardOption(label: '偏业务', hint: '数字')],
    );
    expect(seen.single, 'POST /api/cards');
    expect(card.id, 'a1b2c3d4e5');
    expect(card.options.length, 3);
    client.close();
  });

  test('服务端 400 时把原因带出来', () async {
    final mock = _MockClient(
      (req) async => http.Response.bytes(
        utf8.encode(jsonEncode({'ok': false, 'detail': '卡片标题太短'})),
        400,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ),
    );
    final cards = CardClient(
      baseUrl: 'http://127.0.0.1:8799',
      token: '',
      client: mock,
    );
    await expectLater(
      cards.create(title: 'a'),
      throwsA(
        isA<CardFailure>().having((e) => e.message, 'message', '卡片标题太短'),
      ),
    );
  });
}

class _MockClient extends http.BaseClient {
  _MockClient(this._handler);

  final Future<http.Response> Function(http.BaseRequest) _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final res = await _handler(request);
    return http.StreamedResponse(
      Stream.value(res.bodyBytes),
      res.statusCode,
      headers: res.headers,
    );
  }
}
