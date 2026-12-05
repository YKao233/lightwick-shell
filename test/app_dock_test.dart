import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/app_dock.dart';
import 'package:lightwick_shell/theme.dart';

void main() {
  test('底栏前五格仍是页签，最后多一格只开小助手', () {
    expect(kDockEntries.map((entry) => entry.label).toList(), const [
      '面板',
      '便笺',
      '收藏',
      '工具',
      '设置',
      '小助手',
    ]);
    expect(kDockEntries.where((entry) => entry.action).length, 1);
    expect(kDockEntries.last.action, isTrue);
  });

  testWidgets('标准药丸在 320 宽也放得下「小助手」三个字', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          bottomNavigationBar: AppDock(
            skin: HanaSkin.lightChrome,
            current: 0,
            onPick: (_) {},
            onAssistant: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final dock = tester.getRect(find.byType(AppDock));
    final label = tester.getRect(find.text('小助手'));
    // 三个 10.5 号汉字约 31.5 宽；只裁下两个字时只剩 24 左右。
    expect(label.width, greaterThan(28));
    expect(label.left, greaterThan(dock.left));
    expect(label.right, lessThan(dock.right));
    expect(tester.takeException(), isNull);
  });
}
