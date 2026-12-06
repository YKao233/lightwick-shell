// 卡片离屏渲染：把选择卡放进对话那样的底上，拍浅/深两张，看材质和字号对不对。
// 自由卡在测试里没有平台视图，只画到「去网页版看」那一行，这里主要看选择卡。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/cards.dart';
import 'package:lightwick_shell/agent/cards_view.dart';
import 'package:lightwick_shell/agent/agent_material.dart';
import 'package:lightwick_shell/theme.dart';

const _out = '/home/yao/灯芯/日常/项目/小花手帐/交付物/卡片-20261202';
const _cjk = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';
const _serif = '/usr/share/fonts/opentype/noto/NotoSerifCJK-Regular.ttc';
const _icons =
    '/home/yao/flutter-sdk-rw/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';

Future<ByteData> _bytes(String path) async =>
    ByteData.view(Uint8List.fromList(await File(path).readAsBytes()).buffer);

Future<void> _loadFonts() async {
  kSans = 'Roboto';
  final shot = FontLoader('Shot')..addFont(_bytes(_cjk));
  final roboto = FontLoader('Roboto')..addFont(_bytes(_cjk));
  final serif = FontLoader('Noto Serif CJK SC')..addFont(_bytes(_serif));
  final sans = FontLoader('Noto Sans CJK SC')..addFont(_bytes(_cjk));
  final sans2 = FontLoader('Noto Sans SC')..addFont(_bytes(_cjk));
  final icons = FontLoader('MaterialIcons')..addFont(_bytes(_icons));
  await Future.wait([
    shot.load(),
    roboto.load(),
    serif.load(),
    icons.load(),
    sans.load(),
    sans2.load(),
  ]);
}

final _choice = HandCard.fromJson({
  'id': 'a1b2c3d4e5',
  'kind': 'choice',
  'title': '周报写成哪个方向',
  'note': '各写两段，剩下的我补',
  'badge': '两个方向',
  'mode': 'list',
  'confirm': '就这个',
  'hint': '点了我就接着写',
  'options': [
    {'label': '偏业务', 'hint': '给她看得懂的数字', 'tone': 'accent'},
    {'label': '偏过程', 'hint': '记录怎么想出来的'},
    {'label': '两段都要'},
  ],
});

final _free = HandCard.fromJson({
  'id': 'f1e2d3c4b5',
  'kind': 'free',
  'title': '这周三件事',
  'note': '一件在收尾，两件刚开始',
  'badge': '本周',
});

Future<void> _shot(
  WidgetTester tester, {
  required Brightness brightness,
  required String name,
  bool tapOption = false,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  final base = buildTheme(brightness);
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: base.textTheme.apply(fontFamily: 'Shot'),
        primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Shot'),
      ),
      builder: (ctx, child) => RepaintBoundary(key: key, child: child),
      home: Scaffold(
        body: SafeArea(
          child: Builder(
            builder: (context) {
              final skin = ConduitSkin.of(context);
              final t = Tokens.of(context);
              return Container(
                color: skin.canvas,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Text(
                      '我把三种方向写成卡片了，你点一个我就往下写。',
                      style: sansStyle(
                        t,
                        size: ConduitSkin.bodySize,
                        color: skin.ink,
                        height: 1.6,
                      ),
                    ),
                    HandCardView(
                      card: _choice,
                      baseUrl: 'http://127.0.0.1:1/',
                      token: '',
                      enableWebView: false,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '这周的进度我画成卡了。',
                      style: sansStyle(
                        t,
                        size: ConduitSkin.bodySize,
                        color: skin.ink,
                        height: 1.6,
                      ),
                    ),
                    HandCardView(
                      card: _free,
                      baseUrl: 'http://127.0.0.1:1/',
                      token: '',
                      answered: true,
                      enableWebView: false,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (tapOption) {
    await tester.tap(find.text('偏业务'));
    await tester.pumpAndSettle();
  }

  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  final png = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });
  Directory(_out).createSync(recursive: true);
  File('$_out/$name.png').writeAsBytesSync(png!);
}

void main() {
  testWidgets('卡片 · 390 浅色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _shot(
      tester,
      brightness: Brightness.light,
      name: 'card-light',
      tapOption: true,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('卡片 · 390 深色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _shot(tester, brightness: Brightness.dark, name: 'card-dark');
    expect(tester.takeException(), isNull);
  });
}
