import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/api.dart';
import 'package:lightwick_shell/app_dock.dart';
import 'package:lightwick_shell/hana_bento.dart';
import 'package:lightwick_shell/hana_data.dart';
import 'package:lightwick_shell/hana_search.dart';
import 'package:lightwick_shell/home_page.dart';
import 'package:lightwick_shell/panels.dart';
import 'package:lightwick_shell/theme.dart';
import 'package:lightwick_shell/theme_controller.dart';

import 'package:lightwick_shell/todo_client.dart';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

HandItem _item(String group, [String? file]) => HandItem(
  title: group,
  path: 'reports/$group/${file ?? '$group.html'}',
  size: 0,
  mtime: 0,
);

final _data = HandData(
  hiddenCount: 0,
  groups: [
    for (final group in ['照片墙', '工程师面板', '股票面板', '摄影笔记', '试验面板'])
      HandGroup(
        name: group,
        items: [if (group == '股票面板') _item(group, '仓位复盘.html'), _item(group)],
      ),
  ],
);

class _Reports extends HandApi {
  _Reports({this.offlineFirst = false});
  final bool offlineFirst;
  var requests = 0;
  @override
  Future<HandData> fetch() async {
    requests++;
    if (offlineFirst && requests == 1) throw const HandApiError('服务离线');
    return _data;
  }

  @override
  Future<ToolStats> fetchToolStats() async => const ToolStats();
}

class _Facets extends HanaApi {
  _Facets({this.searchOffline = false});
  final bool searchOffline;
  @override
  Future<HanaProjects?> projects() async => (active: 1, pending: 4, working: 8);
  @override
  Future<HanaStock?> stock() async =>
      (dayPct: 1.25, turnover: <double>[20, 25, 21, 32]);
  @override
  Future<HanaEngineer?> engineer() async =>
      (reports: 14, cases: 24, learning: 34);
  @override
  Future<HanaPhotography?> photography() async =>
      (photos: 83, categories: 9, plans: 1);
  @override
  Future<HanaPhotos?> photos() async => (total: 100, thumbnails: <String>[]);
  @override
  Future<List<HanaSearchHit>> search(String query) async {
    if (searchOffline) throw const HandApiError('全文索引离线');
    return [
      HanaSearchHit(
        title: '搜索结果',
        path: 'reports/结果.html',
        detail: '正文提到 $query',
      ),
    ];
  }
}

Finder _tile(String name) => find.byKey(ValueKey('hana-tile-$name'));

void _surface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('纯色背板仍可见胶囊边缘 $brightness', (tester) async {
      _surface(tester, const Size(390, 400));
      final skin = brightness == Brightness.light
          ? HanaSkin.lightChrome
          : HomeSkin.dark;
      final captureKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: RepaintBoundary(
            key: captureKey,
            child: Scaffold(
              backgroundColor: skin.desk,
              bottomNavigationBar: AppDock(
                skin: skin,
                current: 0,
                onPick: (_) {},
                hana: true,
                liquidGlass: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final rim = tester.getRect(find.byKey(const ValueKey('hana-dock-rim')));
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(captureKey),
      );
      final contrast = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final x = (rim.center.dx * 2).floor();
          int index(double y) => ((y * 2).floor() * image.width + x) * 4;
          final edge = index(rim.bottom - 0.75);
          final face = index(rim.bottom - 3.5);
          return [0, 1, 2].fold<int>(
            0,
            (sum, c) =>
                sum +
                (bytes.getUint8(edge + c) - bytes.getUint8(face + c)).abs(),
          );
        } finally {
          image.dispose();
        }
      });
      expect(contrast, greaterThan(30));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('手机首页顺序、配色、两列、真实摘要、额外面板与本地底栏入口', (tester) async {
    _surface(tester, const Size(390, 844));
    final facets = _Facets();
    addTearDown(facets.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: HomePage(api: _Reports(), hanaApi: facets),
      ),
    );
    await tester.pumpAndSettle();
    final dock = find.byType(AppDock);
    for (final entry in kDockEntries) {
      expect(
        find.descendant(of: dock, matching: find.text(entry.label)),
        findsOneWidget,
      );
    }
    // 小助手搬到了底栏，面板头部那颗星标不再有。
    expect(find.byTooltip('小助手'), findsNothing);
    expect(
      tester.widget<Material>(_tile('项目面板')).color,
      const Color(0xFFEFE8F7),
    );
    final project = tester.getRect(_tile('项目面板'));
    final stock = tester.getRect(_tile('股票面板'));
    final engineer = tester.getRect(_tile('工程师面板'));
    final wall = tester.getRect(_tile('照片墙'));
    expect(stock.top, engineer.top);
    expect(stock.right, lessThan(engineer.left));
    expect(project.bottom, lessThan(stock.top));
    expect(stock.bottom, lessThan(wall.top));
    expect(wall.width, project.width);
    expect(find.text('进行中项目'), findsOneWidget);
    expect(find.text('+1.25%'), findsOneWidget);
    expect(find.text('100 张照片'), findsOneWidget);
    final glassDock = find.byKey(const ValueKey('hana-liquid-dock'));
    expect(glassDock, findsOneWidget);
    expect(
      tester.getBottomRight(find.byType(ListView)).dy,
      greaterThan(tester.getTopLeft(glassDock).dy),
    );
    await tester.scrollUntilVisible(_tile('试验面板'), 180);
    await tester.pumpAndSettle();
    final controller = tester
        .widget<HanaBento>(find.byType(HanaBento))
        .controller;
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(_tile('试验面板'), findsOneWidget);
    expect(
      tester.getBottomRight(_tile('试验面板')).dy,
      lessThanOrEqualTo(tester.getTopLeft(dock).dy - 16),
    );
    final offset = controller.offset;
    await tester.tap(find.text('工具'));
    await tester.pumpAndSettle();
    expect(find.byType(HanaBento), findsNothing);
    expect(glassDock, findsOneWidget);
    expect(dock, findsOneWidget);
    await tester.tap(find.text('面板'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<HanaBento>(find.byType(HanaBento)).controller.offset,
      offset,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('正式模式读取面板；小狗不挡设置，键盘收起整个底栏', (tester) async {
    _surface(tester, const Size(320, 800));
    tester.view.padding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewInsets);
    final reports = _Reports();
    final facets = _Facets();
    addTearDown(facets.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.65),
            highContrast: true,
          ),
          child: child!,
        ),
        home: HomePage(api: reports, hanaApi: facets),
      ),
    );
    await tester.pumpAndSettle();
    expect(reports.requests, 1);
    expect(find.textContaining('离线示例'), findsNothing);
    final dock = find.byKey(const ValueKey('hana-liquid-dock'));
    final dockButton = find.descendant(of: dock, matching: find.text('设置'));
    final puppy = find.byKey(const ValueKey('hana-dock-puppy'));
    final rim = find.byKey(const ValueKey('hana-dock-rim'));
    expect(tester.getBottomRight(dockButton).dy, lessThan(776));
    expect(tester.getRect(puppy).overlaps(tester.getRect(dockButton)), isFalse);
    expect(tester.getBottomRight(puppy).dy, tester.getBottomRight(rim).dy);
    expect(tester.getBottomRight(puppy).dx, lessThan(320));
    expect(puppy.hitTestable(), findsNothing);
    final controller = tester
        .widget<HanaBento>(find.byType(HanaBento))
        .controller;
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
      tester.getBottomRight(_tile('试验面板')).dy,
      lessThanOrEqualTo(tester.getTopLeft(dock).dy - 16),
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pumpAndSettle();
    expect(dock, findsNothing);
    expect(puppy, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('五个原生页签共用同一柔光底栏，固定状态与列表尾可见', (tester) async {
    _surface(tester, const Size(375, 600));
    tester.view.padding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewInsets);
    final theme = ThemeController();
    addTearDown(theme.dispose);
    final reports = _Reports();
    final facets = _Facets();
    addTearDown(facets.close);
    await tester.pumpWidget(
      ThemeScope(
        controller: theme,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: HomePage(api: reports, hanaApi: facets),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final dock = find.byKey(const ValueKey('hana-liquid-dock'));
    final bounds = tester.getRect(dock);
    var dockElement = tester.element(dock);
    for (var index = 0; index < kDockEntries.length; index++) {
      // 最后一格是小助手：动作格，不切页签，下面单独测。
      if (kDockEntries[index].action) continue;
      final label = find.descendant(
        of: dock,
        matching: find.text(kDockEntries[index].label),
      );
      await tester.tap(label);
      await tester.pumpAndSettle();
      final appDock = tester.widget<AppDock>(dock);
      expect(appDock.current, index);
      expect(appDock.liquidGlass, isTrue);
      expect(appDock.hana, isTrue);
      expect(find.byKey(const ValueKey('hana-dock-puppy')), findsOneWidget);
      expect(appDock.skin, HanaSkin.lightChrome);
      expect(tester.getRect(dock), bounds);
      expect(tester.element(dock), same(dockElement));
      if (index == 2) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 220);
        await tester.pumpAndSettle();
        expect(dock, findsNothing);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(dock, findsOneWidget);
        dockElement = tester.element(dock);
      }
      if (index == 3) {
        // 工具页多了「换一台电脑」卡，600 高的测试面上同步行要滚一下才露出来。
        await tester.scrollUntilVisible(find.text('稍后刷新'), 200);
        await tester.pumpAndSettle();
        expect(
          tester.getBottomRight(find.text('稍后刷新')).dy,
          lessThan(bounds.top),
        );
      }
    }
    final list = find.byType(ListView);
    expect(tester.getBottomRight(list).dy, greaterThan(bounds.top));
    // 设置页随版本变长，写死 -500 的拖拽不一定到底：滚到「同步列表」出现为止。
    await tester.scrollUntilVisible(
      find.text('同步列表'),
      300,
      scrollable: find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first,
    );
    await tester.pumpAndSettle();
    final tail = find.text('同步列表');
    expect(tester.getBottomRight(tail).dy, lessThan(bounds.top));
    expect(tail.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('底栏小助手是动作格：按下去开小助手，不挪页签', (tester) async {
    _surface(tester, const Size(390, 844));
    final picked = <int>[];
    var assistant = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          backgroundColor: HanaSkin.lightChrome.desk,
          bottomNavigationBar: AppDock(
            skin: HanaSkin.lightChrome,
            current: 0,
            onPick: picked.add,
            onAssistant: () => assistant++,
            hana: true,
            liquidGlass: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final dock = find.byType(AppDock);
    final entry = kDockEntries.singleWhere((entry) => entry.action);
    await tester.tap(
      find.descendant(of: dock, matching: find.text(entry.label)),
    );
    await tester.pumpAndSettle();
    expect(assistant, 1);
    expect(picked, isEmpty);
    expect(tester.widget<AppDock>(dock).current, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('较窄屏与大字深色模式不裁内容，并保留正确的股票主面板路径', (tester) async {
    _surface(tester, const Size(320, 700));
    final controller = ScrollController();
    addTearDown(controller.dispose);
    PanelCard? opened;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.65)),
          child: child!,
        ),
        home: Scaffold(
          body: HanaBento(
            controller: controller,
            cards: buildPanelCards(_data),
            loading: false,
            error: null,
            onRefresh: () async {},
            onOpen: (card) => opened = card,
            onMenu: () {},
            onSearch: () {},
            projects: (active: 2, pending: 88, working: 99),
            engineer: (reports: 14, cases: 24, learning: 34),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(_tile('工程师面板'), 140);
    expect(
      tester.widget<Material>(_tile('工程师面板')).color,
      const Color(0xFF373129),
    );
    expect(
      tester.getTopLeft(_tile('股票面板')).dy,
      lessThan(tester.getTopLeft(_tile('工程师面板')).dy),
    );
    await tester.ensureVisible(_tile('股票面板'));
    await tester.pumpAndSettle();
    await tester.tap(_tile('股票面板'));
    expect(opened?.item?.path, 'reports/股票面板/股票面板.html');
    expect(tester.takeException(), isNull);
  });

  testWidgets('首页待办卡：逾期标出来，点开能看到全部并叫小助手', (tester) async {
    _surface(tester, const Size(390, 844));
    final reports = _Reports();
    final facets = _Facets();
    addTearDown(facets.close);
    final todos = TodoClient(
      baseUrl: 'http://example.test',
      token: 't',
      client: MockClient((_) async {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'count': 2,
              'overdue': 1,
              'today': 1,
              'items': [
                {
                  'id': 'a',
                  'text': '交水费',
                  'due': '昨天',
                  'dueDate': '2026-12-04',
                  'overdue': true,
                },
                {
                  'id': 'b',
                  'text': '拿快递',
                  'due': '今天',
                  'dueDate': '2026-12-05',
                  'today': true,
                },
              ],
            }),
          ),
          200,
        );
      }),
    );
    addTearDown(todos.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: HomePage(api: reports, hanaApi: facets, todos: todos),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(_tile('待办'), 140);
    expect(find.text('交水费'), findsOneWidget);
    expect(find.text('逾期 1'), findsOneWidget);

    await tester.tap(_tile('待办'));
    await tester.pumpAndSettle();
    expect(find.text('让小助手帮我排'), findsOneWidget);
    expect(find.text('拿快递'), findsWidgets);
    expect(find.text('在小助手里说「记一条待办：周五交报告」，我会记下到期日。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('离线时保留项目与底栏，重试恢复；菜单与搜索使用真索引', (tester) async {
    _surface(tester, const Size(375, 667));
    final reports = _Reports(offlineFirst: true);
    final facets = _Facets();
    addTearDown(facets.close);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(api: reports, hanaApi: facets),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('连不上手帐服务'), findsOneWidget);
    expect(_tile('项目面板'), findsOneWidget);
    expect(_tile('股票面板'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(reports.requests, 2);
    expect(find.text('连不上手帐服务'), findsNothing);
    expect(_tile('股票面板'), findsOneWidget);
    await tester.tap(find.byTooltip('面板菜单'));
    await tester.pumpAndSettle();
    expect(find.text('全部面板'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索手帐'));
    await tester.pumpAndSettle();
    expect(find.byType(HanaSearchPage), findsOneWidget);
    await tester.enterText(find.byType(TextField), '照片');
    await tester.pump();
    expect(find.text('照片墙'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('正文提到 照片'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('全文检索离线时保留已读取的面板索引', (tester) async {
    _surface(tester, const Size(390, 844));
    await tester.pumpWidget(
      MaterialApp(
        home: HanaSearchPage(
          api: _Facets(searchOffline: true),
          reports: _data.all,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '照片');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('照片墙'), findsOneWidget);
    expect(find.textContaining('已加载'), findsOneWidget);
  });
}
