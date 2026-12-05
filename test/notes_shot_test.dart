// 便笺页离屏渲染：跑真实 NotesPage + AppDock，导出 PNG 供视觉校准。
// 数据取自本机 /api/note/list 实返回的 7 张便笺，不虚构。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/app_dock.dart';
import 'package:lightwick_shell/notes_page.dart';
import 'package:lightwick_shell/theme.dart';

const _out = '/home/yao/灯芯/日常/项目/小花手帐/交付物/Hana-Soft-Bento/work';
const _cjk = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';
const _icons =
    '/home/yao/toolchains/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';

Future<ByteData> _bytes(String path) async =>
    ByteData.view(Uint8List.fromList(await File(path).readAsBytes()).buffer);

Future<void> _loadFonts() async {
  // 测试环境默认字体会把字画成方块。Noto Sans CJK 同时覆盖中英文。
  final shot = FontLoader('Shot')..addFont(_bytes(_cjk));
  final icons = FontLoader('MaterialIcons')..addFont(_bytes(_icons));
  await Future.wait([shot.load(), icons.load()]);
}

NoteMeta _n(
  String id,
  String title,
  String preview,
  String date,
  String time,
  int chars,
) => NoteMeta(
  id: id,
  title: title,
  preview: preview,
  chars: chars,
  mtime: 0,
  date: date,
  time: time,
);

List<NoteMeta> _notes() => [
  _n(
    '20261130-233916-便笺.md',
    '',
    '生图Key：sk ac65bb99e4178eb8dd658c264461deb89d1d0f946b200e9c9c9',
    '2026-11-30',
    '23:39',
    73,
  ),
  _n('20261127-220144-便笺.md', '', '1tWt0j8RUCr 1tAq9eJ6dsc', '2026-11-27', '22:01', 30),
  _n(
    '20261127-135527-便笺.md',
    '',
    '主剂刚取出:42690cp 硬化剂:43140cp 05号转子 小一号转子（06）\n主剂:10370cp',
    '2026-11-27',
    '13:55',
    96,
  ),
  _n('20261126-110541-便笺.md', '防焊保养时间', '12/8 MEC半年保', '2026-11-26', '11:05', 11),
  _n(
    '20261125-112710-便笺.md',
    '',
    '1. 24排版料号: 726/046/047 A3水准3%左右; P99 1%以下（均外包）\n2. 956 目标良率',
    '2026-11-25',
    '11:27',
    96,
  ),
  _n(
    '20261123-231716-便笺.md',
    'API key',
    'sk 441192b27c3241c28f9b87f53c637951 硅基流动:sk ecshhyuoeuxtingp',
    '2026-11-23',
    '23:17',
    93,
  ),
  _n(
    '20261123-220902-便笺.md',
    'DSH Go',
    '面向刚装好 DSH Go 的小白，用真实暗色界面逐步演示下载安装、首次启动选择',
    '2026-11-23',
    '22:09',
    169,
  ),
];

Future<void> _render(
  WidgetTester tester, {
  required String name,
  required Brightness brightness,
  required Size size,
}) async {
  tester.view.physicalSize = size * 3;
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
      home: RepaintBoundary(
        key: key,
        child: Scaffold(
          backgroundColor: brightness == Brightness.dark
              ? HomeSkin.dark.desk
              : HanaSkin.lightChrome.desk,
          body: NotesPage(load: () async => _notes(), dockClearance: 84),
          bottomNavigationBar: AppDock(
            skin: brightness == Brightness.dark
                ? HomeSkin.dark
                : HanaSkin.lightChrome,
            current: 1,
            onPick: (_) {},
            hana: true,
            liquidGlass: true,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final ctx = tester.element(find.byType(NotesPage));
    await precacheImage(const AssetImage('assets/art/hana-project.webp'), ctx);
  });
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
  File('$_out/$name.png').writeAsBytesSync(png!);
}

void main() {
  testWidgets('便笺页 · 390 浅色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _render(
      tester,
      name: 'render-notes',
      brightness: Brightness.light,
      size: const Size(390, 844),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('便笺页 · 390 深色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _render(
      tester,
      name: 'render-notes-dark',
      brightness: Brightness.dark,
      size: const Size(390, 844),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('便笺页 · 360 浅色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _render(
      tester,
      name: 'render-notes-360',
      brightness: Brightness.light,
      size: const Size(360, 780),
    );
    expect(tester.takeException(), isNull);
  });
}
