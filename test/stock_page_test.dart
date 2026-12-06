import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lightwick_shell/hana_data.dart';
import 'package:lightwick_shell/stock_page.dart';
import 'package:lightwick_shell/stock_service.dart';
import 'package:lightwick_shell/stock_snapshot.dart';

final now = DateTime.utc(2026, 12, 3, 3);

Map<String, Object?> payload({
  String quote = '20261203105500',
  bool full = true,
}) => {
  'ok': true,
  'as_of': '2026-12-03 10:55:00',
  'heat': {
    'ok': true,
    'date': '20261203',
    'ratio': 1.28,
    'estimated': true,
    'amount_yi': 12800,
    'est_yi': 15400,
    'median_yi': 12000,
    'label': '温和放量',
    'series': [7600, 9300, 8900, 12100, 10800],
  },
  'summary': {
    'own': {'market_value': 1000, 'day_pnl': 25, 'accum': 180},
  },
  'groups': [
    {
      'key': 'held',
      'rows': [
        {
          'code': '600001',
          'name': '持仓 A',
          'price': 10,
          'rating': 'A-',
          'rating_score': 83,
          'trend': {'score': 78, 'label': '偏强'},
          'grid': {
            'buy1': 9.75,
            'buy2': 9.50,
            'buy3': 9.25,
            'center': 10.1,
            'sell1': 10.25,
            'sell2': 10.5,
            'sell3': 10.75,
            'date': '20261203',
            'expired': false,
          },
          'quote_time': quote,
          'own_shares': 100,
          if (full) 'own_market_value': 1000,
          'own_cost_value': 830,
          'own_day_pnl': 25,
          'plan': {
            'sells': [
              {
                'label': '卖1',
                'price': 9.50,
                'status': 'pending',
                'action': '减仓 20 股',
              },
              {'label': '卖2', 'price': 8, 'status': 'sold'},
            ],
          },
        },
        {
          'code': 'CUST',
          'name': '代持',
          'own_shares': 0,
          'shares': 100,
          'price': 20,
          'plan': {
            'sells': [
              {'label': '卖1', 'price': 9, 'status': 'pending'},
            ],
          },
        },
      ],
    },
    {
      'key': 'watch',
      'rows': [
        {
          'code': 'BUY',
          'name': '计划 B',
          'price': 1.2,
          'quote_time': quote,
          'plan': {
            'gate': '请核对利差闸',
            'buys': [
              {
                'label': '买1',
                'price': 1.123,
                'status': 'pending',
                'shares': 100,
              },
              {'label': '买2', 'price': 1.3, 'status': 'bought'},
            ],
          },
        },
      ],
    },
    {
      'key': 'ths',
      'meta': {'stale': true},
      'rows': [
        {'code': '600001', 'name': '重叠持仓', 'light': true, 'price': 10},
        {
          'code': '600099',
          'name': '同花顺 C',
          'light': true,
          'price': 12,
          'chg_pct': 3,
        },
      ],
    },
  ],
  'stale': [
    {'code': 'OBS', 'name': '观察 C'},
  ],
};

void main() {
  testWidgets('settings no longer offer the legacy stock page', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StockPage(
          load: () async => StockSnapshot.fromJson(payload(), now: now),
          initialTab: 3,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('隐藏市值、盈亏与占比'), findsOneWidget);
    expect(find.text('原股票工具'), findsNothing);
    expect(find.text('原股票网页'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test(
    'distinguishes self-owned values, the plan sides and explicit status',
    () {
      final data = StockSnapshot.fromJson(payload(), now: now);
      expect(data.marketValue, 1000);
      expect(data.day, 25);
      expect(data.accumulated, 180);
      expect(data.concentration, 100);
      expect(data.holdings.single.name, '持仓 A');
      expect(data.reminders.map((r) => r.side), [
        StockSide.sell,
        StockSide.buy,
        StockSide.watch,
      ]);
      expect(data.reminders.map((r) => r.state), [
        StockReminderState.review,
        StockReminderState.waiting,
        StockReminderState.observing,
      ]);
      expect(data.reminders.first.detail, contains('减仓 20 股'));
      expect(data.reminders[1].detail, contains('计划数量 100'));
      expect(data.reminders[1].condition, contains('1.123'));
      expect(stockMoney(-128560.00, signed: true), '−128,560.00');
    },
  );

  test('a previous market date or an incomplete portfolio is not new data', () {
    final data = StockSnapshot.fromJson(
      payload(quote: '20261202145500', full: false),
      now: now,
    );
    expect(data.marketValue, isNull);
    expect(data.day, isNull);
    expect(data.accumulated, isNull);
    expect(data.concentration, isNull);
    expect(
      data.reminders.where((r) => r.state == StockReminderState.noQuote),
      hasLength(2),
    );
    expect(
      () => StockSnapshot.fromJson({'ok': false}, now: now),
      throwsFormatException,
    );
  });

  test(
    'existing HanaApi feeds the stock projection through a read-only GET',
    () async {
      final api = HanaApi(
        MockClient((req) async {
          expect(req.method, 'GET');
          expect(req.url.path, '/api/stocks/dashboard');
          return http.Response(
            jsonEncode(payload()),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(api.close);
      expect((await api.stockSnapshot(now: now)).reminders, hasLength(3));
    },
  );

  for (final width in [320.0, 390.0, 430.0]) {
    testWidgets('loads and filters native stock panel at width $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: width == 430 ? ThemeData.dark() : ThemeData.light(),
          home: StockPage(
            load: () async => StockSnapshot.fromJson(payload(), now: now),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('今日操作提醒'), findsOneWidget);
      expect(find.text('1,000.00'), findsWidgets);
      expect(find.text('市场热度'), findsOneWidget);
      await tester.tap(find.text('今日操作提醒'));
      await tester.pumpAndSettle();
      expect(find.text('计划 B'), findsOneWidget);
      await tester.tap(find.text('卖出 1'));
      await tester.pumpAndSettle();
      expect(find.text('计划 B'), findsNothing);
      expect(find.text('达价待确认'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('查看全部 →'), 200);
      await tester.tap(find.text('查看全部 →'));
      await tester.pumpAndSettle();
      expect(find.text('我的持仓'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的'));
      await tester.pumpAndSettle();
      expect(find.text('原股票工具'), findsNothing);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.text('总览'));
      await tester.pumpAndSettle();
      expect(find.text('1,000.00'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'separates technical strength, report rating, overlap and expired grids',
    () {
      final raw = payload();
      final groups = raw['groups'] as List;
      final held = groups.first['rows'] as List;
      held[1]['grid'] = {'buy1': 19, 'to_buy1_pct': -4.0, 'expired': true};
      final data = StockSnapshot.fromJson(raw, now: now);
      final sorted = data.sorted(StockGroup.held, StockSort.weakest);
      expect(sorted.first.strength, 78);
      expect(sorted.first.t('rating'), 'A-');
      expect(sorted.last.level('buy1'), isNull);
      expect(sorted.last.buyDistance, isNull);
      expect(data.instruments[StockGroup.ths]!.first.name, '持仓 A');
      expect(data.instruments[StockGroup.ths]!.last.light, isTrue);
      expect(data.heat!.estimated, isTrue);
      expect(data.heat!.current, isTrue);
      expect(data.thsStale, isTrue);
    },
  );

  testWidgets(
    'opens grid and rating details, then refreshes only explicitly syncing THS',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 812));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var synced = 0, reportCalls = 0;
      final service = StockService(
        MockClient((req) async {
          expect(req.method, 'GET');
          expect(req.url.path, '/api/stocks/report');
          expect(req.url.queryParameters['code'], '600001');
          reportCalls++;
          return http.Response(
            jsonEncode({
              'ok': true,
              'code': '600001',
              'name': '持仓 A',
              'report': true,
              'card': false,
              'merged': false,
              'report_date': '20261203',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(service.close);
      await tester.pumpWidget(
        MaterialApp(
          home: StockPage(
            load: () async => StockSnapshot.fromJson(payload(), now: now),
            loadThs: () async {
              synced++;
              return StockSnapshot.fromJson(payload(), now: now);
            },
            service: service,
            initialTab: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('强弱 78 · 偏强'), findsOneWidget);
      await tester.tap(find.text('持仓 A'));
      await tester.pumpAndSettle();
      expect(find.text('自有股数'), findsOneWidget);
      await tester.tap(find.text('网格'));
      await tester.pumpAndSettle();
      expect(find.text('网格中轴'), findsOneWidget);
      expect(find.text('卖 3'), findsOneWidget);
      await tester.tap(find.text('评级'));
      await tester.pumpAndSettle();
      expect(find.text('紫苏叶基本面评级'), findsOneWidget);
      expect(find.text('报告原文'), findsOneWidget);
      expect(reportCalls, 1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('同花顺'));
      await tester.pumpAndSettle();
      expect(synced, 0);
      await tester.tap(find.text('同步同花顺'));
      await tester.pumpAndSettle();
      expect(synced, 1);
      await tester.tap(find.text('同花顺 C'));
      await tester.pumpAndSettle();
      expect(find.text('该标的仅同步行情，未提供持仓、评级或网格数据。'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('holding cards show web-style metrics and honor privacy', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final raw = payload();
    final rows = ((raw['groups'] as List).first['rows'] as List);
    rows[0].addAll(<String, Object>{
      'chg_pct': 0.62,
      'valuation': '估值适中',
      'candidate': '核心池',
      'own_cost': 8.5,
      'own_pnl': 150,
      'own_pnl_pct': 17.65,
      'custody_shares': 50,
      'volume': {'surge': true, 'tier': 'unusual'},
      'report': {'stale': true, 'latest_label': '三季报'},
    });
    rows[1].addAll(<String, Object>{
      'grid': {'buy1': 19.35, 'sell1': 23, 'expired': true},
      'custody_shares': 100,
      'pnl': 121,
      'cost': 7,
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: StockPage(
          load: () async => StockSnapshot.fromJson(raw, now: now),
          initialTab: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('成本 8.50 · 自有 100 股 · 代持 50 股'), findsOneWidget);
    expect(find.text('+17.65% · +150.00 元'), findsOneWidget);
    expect(find.text('三季报已出 · 待重评'), findsOneWidget);
    expect(find.text('估值适中'), findsOneWidget);
    expect(find.text('买3 9.25', findRichText: true), findsOneWidget);
    expect(find.text('卖1 9.500', findRichText: true), findsOneWidget);
    expect(find.text('网格过期 · 待重算'), findsOneWidget);
    expect(find.text('买1 19.35', findRichText: true), findsNothing);
    expect(find.textContaining('121.00'), findsNothing);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('隐藏市值、盈亏与占比'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('总览'));
    await tester.pumpAndSettle();
    expect(find.text('••••'), findsWidgets);
    expect(find.textContaining('150.00'), findsNothing);
    expect(find.textContaining('代持 50 股'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed refresh has an explicit retry and no fabricated values', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StockPage(
          load: () async {
            if (calls++ == 0) throw StateError('offline');
            return StockSnapshot.fromJson(payload(), now: now);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('暂时读不到股票数据'), findsOneWidget);
    expect(find.text('原股票工具'), findsNothing);
    expect(find.text('1,000.00'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('今日操作提醒'), findsOneWidget);
  });
}
