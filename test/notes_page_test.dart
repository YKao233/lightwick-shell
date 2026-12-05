import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/notes_page.dart';
import 'package:lightwick_shell/theme.dart';

/// 便笺页这一版的两件事：默认是「最近」跨天索引，星期条横滑就落到某一天；
/// 放大镜能进搜索。日期行的连续滑动、甩动仍然由 PageView 承载。
Widget _app(Widget child) => MaterialApp(
  theme: buildTheme(Brightness.light),
  home: Scaffold(body: child),
);

String _md(DateTime d) => '${d.month}月${d.day}日';

/// 单日视图的分区标题是「12月2日」，用它判断当前落在哪一天。
Finder _dayHead(DateTime d) => find.text(_md(d));

/// 那天没有便笺时的空态文案，也能证明当前落在哪一天。
Finder _emptyOn(DateTime d) => find.text('${_md(d)}，还没有留下便笺。');

/// 今天、昨天各一张，够撑出「最近」列表。
List<NoteMeta> _two() {
  final today = DateTime.now();
  final y = today.subtract(const Duration(days: 1));
  String key(DateTime d) =>
      '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}-090000-便笺.md';
  return [
    NoteMeta(
      id: key(today),
      title: '今天的便笺',
      preview: '今天写的东西',
      chars: 12,
      mtime: 0,
      date:
          '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}',
      time: '09:00',
    ),
    NoteMeta(
      id: key(y),
      title: '昨天的便笺',
      preview: '昨天写的东西',
      chars: 12,
      mtime: 0,
      date:
          '${y.year}-${y.month.toString().padLeft(2, '0')}-${y.day.toString().padLeft(2, '0')}',
      time: '21:00',
    ),
  ];
}

void main() {
  testWidgets('星期条左滑 = 后一天，右滑 = 前一天', (tester) async {
    await tester.pumpWidget(_app(NotesPage(load: () async => _two())));
    await tester.pump();

    final today = DateTime.now();
    // 默认是「最近」，不是某一天
    expect(find.text('最近'), findsOneWidget);

    final strip = find.byKey(const ValueKey('note-head'));
    await tester.drag(strip, const Offset(-80, 0));
    await tester.pumpAndSettle();
    expect(_emptyOn(today.add(const Duration(days: 1))), findsOneWidget);

    await tester.drag(strip, const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(_dayHead(today), findsOneWidget);

    // 再往右滑就到昨天了
    await tester.drag(strip, const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(_dayHead(today.subtract(const Duration(days: 1))), findsOneWidget);
  });

  testWidgets('甩一下能一口气划过好几天，不是一格一格挪', (tester) async {
    await tester.pumpWidget(_app(NotesPage(load: () async => _two())));
    await tester.pump();

    final today = DateTime.now();
    final strip = find.byKey(const ValueKey('note-head'));

    await tester.fling(strip, const Offset(-320, 0), 1600);
    await tester.pumpAndSettle();

    // 今天和明天都翻过去了，落点在更后面的某一天
    expect(_dayHead(today), findsNothing);
    expect(_dayHead(today.add(const Duration(days: 1))), findsNothing);
    final landed = [for (var d = 2; d <= 12; d++) today.add(Duration(days: d))]
        .where((d) => _emptyOn(d).evaluate().isNotEmpty)
        .toList();
    expect(landed, isNotEmpty, reason: '甩完应该落在往后好几天里的某一天');
    expect(landed.length, 1);
  });

  testWidgets('放大镜进搜索态：出现输入框和提示，返回能退出', (tester) async {
    await tester.pumpWidget(_app(NotesPage(load: () async => _two())));
    await tester.pump();

    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.textContaining('输入两个字以上'), findsOneWidget);
    // 搜索态里星期条让位了
    expect(find.byKey(const ValueKey('note-head')), findsNothing);

    await tester.tap(find.byIcon(Icons.arrow_back_ios_new));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const ValueKey('note-head')), findsOneWidget);
    expect(find.text('最近'), findsOneWidget);
  });

  testWidgets('窄屏深色不溢出；只有星期条能滑，空白处拖不动', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(body: NotesPage(load: () async => const <NoteMeta>[])),
      ),
    );
    await tester.pump();

    final today = DateTime.now();
    expect(find.text('还没有便笺。'), findsOneWidget);

    // 空白处拖：不该换日，手势只认星期条
    await tester.drag(find.text('还没有便笺。'), const Offset(-90, 0));
    await tester.pumpAndSettle();
    expect(find.text('还没有便笺。'), findsOneWidget);
    expect(_emptyOn(today), findsNothing);

    // 星期条横滑：换到明天（窄屏一格约 40px，别拖过头）
    await tester.drag(
      find.byKey(const ValueKey('note-head')),
      const Offset(-45, 0),
    );
    await tester.pumpAndSettle();
    expect(_emptyOn(today.add(const Duration(days: 1))), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
