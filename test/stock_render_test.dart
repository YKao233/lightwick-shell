// Optional offscreen native Flutter preview, using fixture data only.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/stock_page.dart';
import 'package:lightwick_shell/stock_snapshot.dart';

import 'stock_page_test.dart' show now, payload;

const out = String.fromEnvironment('STOCK_PREVIEW_PNG');
const cjk = String.fromEnvironment('STOCK_PREVIEW_FONT');
const icons = String.fromEnvironment('STOCK_PREVIEW_ICONS');
const holdings = bool.fromEnvironment('STOCK_PREVIEW_HOLDINGS');
const settings = bool.fromEnvironment('STOCK_PREVIEW_SETTINGS');

Map<String, Object?> _previewPayload() {
  final raw = payload();
  if (holdings) {
    final rows = ((raw['groups'] as List).first['rows'] as List);
    rows[0].addAll(<String, Object>{
      'name': '示例科技',
      'chg_pct': 0.62,
      'valuation': '估值适中',
      'own_cost': 8.5,
      'own_pnl': 150,
      'own_pnl_pct': 17.65,
      'trend': {'score': 78, 'label': '偏强', 'ret_pct': 12.4, 'ratio': 1.08},
      'volume': {'surge': true, 'tier': 'unusual'},
    });
    rows[1].addAll(<String, Object>{
      'code': '600099',
      'name': '示例材料',
      'chg_pct': -1.06,
      'quote_time': '20261203105500',
      'own_shares': 100,
      'own_cost': 20.8,
      'own_pnl': -80,
      'own_pnl_pct': -3.85,
      'grid': {'expired': true},
      'plan': {
        'buys': [
          {'label': '买1', 'price': 19, 'status': 'pending'},
        ],
      },
    });
  }
  return raw;
}

void main() {
  testWidgets('离屏 Flutter 股票总览（演示数据）', (tester) async {
    final key = GlobalKey();
    await tester.runAsync(() async {
      Future<void> load(String family, String file) => (FontLoader(
        family,
      )..addFont(File(file).readAsBytes().then(ByteData.sublistView))).load();
      await load('StockPreview', cjk);
      await load('MaterialIcons', icons);
    });
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 88, bottom: 68);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'StockPreview'),
        builder: (_, child) => RepaintBoundary(key: key, child: child),
        home: StockPage(
          load: () async => StockSnapshot.fromJson(_previewPayload(), now: now),
          initialTab: settings
              ? 3
              : holdings
              ? 1
              : 0,
        ),
      ),
    );
    await tester.runAsync(() async {
      await precacheImage(
        const AssetImage('assets/art/hana-dock-puppy.png'),
        tester.element(find.byType(StockPage)),
      );
    });
    await tester.pumpAndSettle();
    if (holdings) {
      expect(find.text('示例科技'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final image = await box.toImage(pixelRatio: 2);
      try {
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await File(out).writeAsBytes(png.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }, skip: out.isEmpty || cjk.isEmpty || icons.isEmpty);
}
