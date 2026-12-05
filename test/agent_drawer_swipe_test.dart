import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/agent_page.dart';
import 'package:lightwick_shell/theme.dart';

void main() {
  final dir = '${Directory.current.path}/build/agent_drawer_swipe';
  setUpAll(() => Directory(dir).createSync(recursive: true));
  tearDownAll(() {
    try {
      Directory(dir).deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.lightwick.handbook/paths'),
          (call) async {
            if (call.method == 'filesDir') return dir;
            return null;
          },
        );
    await tester.pumpWidget(
      MaterialApp(theme: buildTheme(Brightness.light), home: const AgentPage()),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    });
    await tester.pumpAndSettle();
  }

  Future<void> swipe(WidgetTester tester, Offset from, double dx) async {
    final g = await tester.startGesture(from);
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset(from.dx + dx * i / 10, from.dy));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
  }

  testWidgets('任意位置往右划都能拉出抽屉', (tester) async {
    await boot(tester);
    expect(find.byType(Drawer), findsNothing);

    // 贴边（系统手势区）仍要能开。
    await swipe(tester, const Offset(2, 400), 300);
    expect(find.byType(Drawer), findsOneWidget);
    Navigator.of(tester.element(find.byType(Drawer))).pop();
    await tester.pumpAndSettle();

    // 屏幕中间起手：感应区是整屏宽，不用去够左边那一条。
    await swipe(tester, const Offset(120, 400), 250);
    expect(find.byType(Drawer), findsOneWidget);
    Navigator.of(tester.element(find.byType(Drawer))).pop();
    await tester.pumpAndSettle();

    // 页头中间起手也能开（抽屉宽约 86% 屏，划距要过半才会停住）。
    await swipe(tester, const Offset(200, 200), 190);
    expect(find.byType(Drawer), findsOneWidget);
  });
}
