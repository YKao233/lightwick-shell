import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/api.dart';
import 'package:lightwick_shell/theme.dart';
import 'package:lightwick_shell/tools_page.dart';
import 'package:lightwick_shell/web_kit.dart';

HandItem _item(String title, String path, DateTime when) => HandItem(
  title: title,
  path: path,
  mtime: when.millisecondsSinceEpoch,
  size: 4096,
);

HandData _data(List<HandGroup> groups) =>
    HandData(hiddenCount: 0, groups: groups);

Future<void> _pump(
  WidgetTester tester, {
  HandData? data,
  ToolStats? stats,
  void Function(String, String)? onOpen,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: ToolsPage(
          skin: HanaSkin.lightChrome,
          data: data,
          stats: stats,
          onOpen: onOpen ?? (_, _) {},
          dockClearance: 0,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('换一台电脑是入口，点开才显示步骤', (tester) async {
    await _pump(tester, data: _data(const []));
    expect(find.text('换一台电脑'), findsOneWidget);
    expect(find.textContaining('8765/pair'), findsNothing);
    await tester.tap(find.text('换一台电脑'));
    await tester.pumpAndSettle();
    expect(find.textContaining('8765/pair'), findsOneWidget);
    expect(find.text('电脑地址'), findsOneWidget);
    expect(find.text('6 位配对码'), findsOneWidget);
    expect(find.text('连上它'), findsOneWidget);
  });


  testWidgets('只数真实报告：收藏夹/小说/摄影笔记不计入', (tester) async {
    final now = DateTime(2026, 12, 1, 9, 9);
    await _pump(
      tester,
      data: _data([
        HandGroup(name: '灯芯体检', items: [_item('灯芯体检', 'a.html', now)]),
        HandGroup(name: '收藏夹', items: [_item('剪藏', 'b.html', now)]),
        HandGroup(name: '小说', items: [_item('诡秘之主 · 笔记本', 'c.html', now)]),
      ]),
      stats: const ToolStats(todayTokens: 3685608, novelCount: 3),
    );

    expect(find.text('灯芯体检'), findsOneWidget);
    expect(find.text('剪藏'), findsNothing);
    expect(find.text('诡秘之主 · 笔记本'), findsNothing);
    expect(find.text('1 个分组 · 1 份'), findsOneWidget);
    expect(find.text('全部 1 份'), findsOneWidget);
    // 今日 Token 按万折算，小说在架数用接口值。
    expect(find.text('368.6'), findsOneWidget);
    expect(find.text('3 本在架'), findsOneWidget);
  });

  testWidgets('最近更新只列四条，其余走「全部」', (tester) async {
    final base = DateTime(2026, 11, 29, 16, 16);
    await _pump(
      tester,
      data: _data([
        HandGroup(
          name: '工作台',
          items: [
            for (var i = 0; i < 6; i++)
              _item('报告 $i', 'r$i.html', base.add(Duration(hours: i))),
          ],
        ),
      ]),
      stats: const ToolStats(novelCount: 0),
    );

    // 时间倒序：报告 5/4/3/2 在前四行，报告 1/0 收起。
    expect(find.text('报告 5'), findsOneWidget);
    expect(find.text('报告 2'), findsOneWidget);
    expect(find.text('报告 1'), findsNothing);
    expect(find.text('全部 6 份'), findsOneWidget);
  });

  testWidgets('整卡可点：行、全部、体检、Token 都报到原路由', (tester) async {
    final opened = <String>[];
    final now = DateTime(2026, 12, 1, 9, 9);
    await _pump(
      tester,
      data: _data([
        HandGroup(name: '灯芯体检', items: [_item('灯芯体检', 'x/a.html', now)]),
      ]),
      stats: const ToolStats(todayTokens: 1200, novelCount: 1),
      onOpen: (title, url) => opened.add('$title|$url'),
    );

    await tester.tap(find.text('灯芯体检'));
    await tester.pump();
    expect(opened.last, '灯芯体检|${HandApi.urlFor('x/a.html')}');

    await tester.tap(find.text('全部 1 份'));
    await tester.pump();
    expect(opened.last, '报告|${appViewUrl('library')}');

    await tester.tap(find.text('体检').first);
    await tester.pump();
    expect(opened.last, '体检|${appViewUrl('checkup')}');

    await tester.tap(find.text('Token 面板'));
    await tester.pump();
    expect(
      opened.last,
      'Token 面板|${HandApi.urlFor('reports/Token面板/Token用量面板.html')}',
    );
  });

  testWidgets('没数据时是空态而不是零', (tester) async {
    await _pump(tester, data: null, stats: null);

    expect(find.text('报告库还没同步过来，下拉面板刷新一次。'), findsOneWidget);
    expect(find.text('打开报告库'), findsOneWidget);
    expect(find.text('还没读到'), findsOneWidget);
    // Token 与体检没有数字可显示，用破折号，不编 0。
    expect(find.text('—'), findsAtLeastNWidgets(2));
  });

  testWidgets('360 宽深色不溢出', (tester) async {
    final now = DateTime(2026, 12, 1, 9, 9);
    tester.view.physicalSize = const Size(360, 780) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: ToolsPage(
            skin: HomeSkin.dark,
            data: _data([
              HandGroup(
                name: '工作台',
                items: [
                  _item('工作台 · 工程师面板的一部分很长很长的标题', 'a.html', now),
                ],
              ),
            ]),
            stats: const ToolStats(todayTokens: 3685608, novelCount: 12),
            onOpen: (_, _) {},
            dockClearance: 84,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('1 个分组 · 1 份'), findsOneWidget);
  });
}

