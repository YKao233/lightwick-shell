// 「快捷回复」那张卡：带「不回答」和「其他回答」，拍一张给她看。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/agent_material.dart';
import 'package:lightwick_shell/agent/cards.dart';
import 'package:lightwick_shell/agent/cards_view.dart';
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

final _ask = HandCard.fromJson({
  'id': 'q1w2e3r4t5',
  'kind': 'choice',
  'title': '早上先做哪件',
  'note': '两件都不急，只是定个顺序',
  'badge': '问一句',
  'mode': 'list',
  'confirm': '就这个',
  'hint': '不选也行',
  'allowSkip': true,
  'allowCustom': true,
  'options': [
    {'label': '股票复盘', 'hint': '十分钟'},
    {'label': '云南路书', 'hint': '要挑照片'},
    {'label': '先把便笺清一遍', 'hint': '九条没读'},
  ],
});

void main() {
  testWidgets('快捷回复卡 · 390 浅色', (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final base = buildTheme(Brightness.light);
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
                        '这两件都不急，你挑一个先做的，剩下的我等你说。',
                        style: sansStyle(
                          t,
                          size: ConduitSkin.bodySize,
                          color: skin.ink,
                          height: 1.6,
                        ),
                      ),
                      HandCardView(
                        card: _ask,
                        baseUrl: 'http://127.0.0.1:1/',
                        token: '',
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
    await tester.tap(find.text('其他回答'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '先睡个回笼觉');
    await tester.pumpAndSettle();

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
    File('$_out/quick-reply.png').writeAsBytesSync(png!);
  });
}
