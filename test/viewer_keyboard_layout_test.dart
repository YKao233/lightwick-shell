import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/app_dock.dart';
import 'package:lightwick_shell/viewer_page.dart';

const _page = Key('page');
const _dock = Key('dock');
const _screenHeight = 600.0;
const _safeBottom = 24.0;

Widget _frame(double ime, {Widget? dock}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(
      viewPadding: const EdgeInsets.only(bottom: _safeBottom),
      viewInsets: EdgeInsets.only(bottom: ime),
      padding: EdgeInsets.only(bottom: math.max(0, _safeBottom - ime)),
    ),
    child: Scaffold(
      resizeToAvoidBottomInset: false,
      body: ViewerKeyboardLayout(
        dock: dock,
        child: const SizedBox.expand(key: _page),
      ),
    ),
  ),
);

void main() {
  testWidgets('dock stays at the screen edge, including on keyboard close', (
    tester,
  ) async {
    const extent = AppDock.standardHeight + _safeBottom;
    var taps = 0;
    final dock = SafeArea(
      top: false,
      child: GestureDetector(
        key: _dock,
        behavior: HitTestBehavior.opaque,
        onTap: () => taps++,
        child: const SizedBox.expand(),
      ),
    );
    for (final ime in [0.0, 10.0, extent, 180.0, 250.0, 150.0, 30.0, 0.0]) {
      await tester.pumpWidget(_frame(ime, dock: dock));
      final pageBottom = _screenHeight - math.max(extent, ime);
      expect(tester.getBottomLeft(find.byKey(_page)).dy, pageBottom);
      if (ime >= extent) {
        expect(find.byKey(_dock), findsNothing);
      } else {
        final rect = tester.getRect(find.byKey(_dock));
        expect(rect.top, _screenHeight - extent);
        expect(rect.height, AppDock.standardHeight);
        final previousTaps = taps;
        await tester.tapAt(Offset(rect.center.dx, rect.top + 4));
        expect(taps, previousTaps + (ime == 0 ? 1 : 0));
      }
    }
    expect(taps, 2);
  });

  testWidgets('a viewer without a dock reserves only the keyboard inset', (
    tester,
  ) async {
    for (final ime in [0.0, 20.0, 250.0, 0.0]) {
      await tester.pumpWidget(_frame(ime));
      expect(tester.getBottomLeft(find.byKey(_page)).dy, _screenHeight - ime);
    }
  });
}
