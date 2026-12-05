import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/theme.dart';

const _out = '/home/yao/灯芯/日常/项目/小花手帐/交付物/Hana-Soft-Bento/work';
const _cjk = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';

Future<ByteData> _bytes(String path) async =>
    ByteData.view(Uint8List.fromList(await File(path).readAsBytes()).buffer);

void main() {
  testWidgets('probe', (tester) async {
    await tester.runAsync(() async {
      final l = FontLoader('Shot')..addFont(_bytes(_cjk));
      await l.load();
    });
    final t = Tokens.light;
    final base = buildTheme(Brightness.light);
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: base.copyWith(
          textTheme: base.textTheme.apply(fontFamily: 'Shot'),
          primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Shot'),
        ),
        home: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: Colors.white,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 40),
                Text(
                  'A plain 图片 · 337 KB · 11/29 21:32',
                  style: sansStyle(t, size: 11.5, color: Colors.black),
                ),
                const SizedBox(height: 12),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '#防焊   ',
                        style: sansStyle(t, size: 11.5, color: Colors.purple),
                      ),
                      TextSpan(
                        text: 'B rich 图片 · 337 KB · 11/29 21:32',
                        style: sansStyle(t, size: 11.5, color: Colors.black),
                      ),
                    ],
                  ),
                  maxLines: 1,
                ),
                const SizedBox(height: 12),
                Text.rich(
                  TextSpan(
                    style: sansStyle(t, size: 11.5, color: Colors.black),
                    children: [
                      TextSpan(
                        text: '#防焊   ',
                        style: sansStyle(t, size: 11.5, color: Colors.purple),
                      ),
                      const TextSpan(text: 'C rich-root 图片 · 337 KB'),
                    ],
                  ),
                  maxLines: 1,
                ),
                const SizedBox(height: 12),
                RichText(
                  text: TextSpan(
                    style: sansStyle(t, size: 11.5, color: Colors.black),
                    children: const [TextSpan(text: 'D richtext 图片 · 337 KB')],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(key),
    );
    final png = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List();
    });
    File('$_out/probe-font.png').writeAsBytesSync(png!);
  });
}
