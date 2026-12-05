// 设置页离屏渲染：跑真实 SettingsPage + AppDock，导出 PNG 供视觉校准。
// 数据取自本机 /api/reports 实返回（已隐藏 19 项），不虚构。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/api.dart';
import 'package:lightwick_shell/app_dock.dart';
import 'package:lightwick_shell/settings_page.dart';
import 'package:lightwick_shell/theme.dart';
import 'package:lightwick_shell/theme_controller.dart';

const _out = '/home/yao/灯芯/日常/项目/小花手帐/交付物/Hana-Soft-Bento/work';
const _cjk = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';
const _icons =
    '/home/yao/toolchains/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';

Future<ByteData> _bytes(String path) async =>
    ByteData.view(Uint8List.fromList(await File(path).readAsBytes()).buffer);

Future<void> _loadFonts() async {
  final loaders = <Future<void>>[
    for (final family in ['Shot', ...kSansFallback])
      (FontLoader(family)..addFont(_bytes(_cjk))).load(),
    (FontLoader('MaterialIcons')..addFont(_bytes(_icons))).load(),
  ];
  await Future.wait(loaders);
}

/// 本机 /api/reports 的 hidden 列表原样搬过来（19 条，标题与存在性都真实）。
HandData _data() => HandData(
  hiddenCount: 19,
  groups: const [],
  hidden: const [
    HiddenItem(
      path: 'reports/UI改版/手帐风效果图.html',
      title: '小花手帐 · 手帐风效果图',
      exists: true,
    ),
    HiddenItem(path: 'reports/UI改版/文件风效果图.html', title: '文件风效果图', exists: true),
    HiddenItem(
      path: 'reports/工程师面板/WLI放板.html',
      title: 'WLI 放板作业卡',
      exists: true,
    ),
    HiddenItem(path: 'reports/工程师面板/制程分析.html', title: '制程分析', exists: true),
    HiddenItem(path: 'reports/工程师面板/卡片库.html', title: '卡片库', exists: true),
    HiddenItem(path: 'reports/工程师面板/工程师汇报.html', title: '工程师面板', exists: true),
    HiddenItem(path: 'reports/工程师面板/材料判断.html', title: '材料判断', exists: true),
    HiddenItem(path: 'reports/工程师面板/疑问簿.html', title: '疑问簿', exists: true),
    HiddenItem(
      path: 'reports/工程师面板/跟板记录单.html',
      title: '跟板记录单：先分层，再定行',
      exists: true,
    ),
    HiddenItem(
      path: 'reports/工程师面板/黏度测量.html',
      title: '黏度测量 · 方法与判据',
      exists: true,
    ),
    HiddenItem(
      path: 'reports/蜜月旅行/云南旅行问答清单.html',
      title: '云南旅行 · 需求问答清单',
      exists: true,
    ),
    HiddenItem(
      path: 'reports/蜜月旅行/云南路书_大理丽江香格里拉_v1.html',
      title: '云南蜜月 · 12 天手帐',
      exists: true,
    ),
    HiddenItem(
      path: 'reports/蜜月旅行/大理古城游玩图_11-04.html',
      title: '11/4 大理古城游玩图',
      exists: true,
    ),
    HiddenItem(
      path: 'reports/蜜月旅行/洱海东线游玩图_11-05.html',
      title: '11/5 洱海东线游玩图',
      exists: true,
    ),
    HiddenItem(
      path: 'reports/蜜月旅行/蜜月行李对照清单_双人版.html',
      title: '云南蜜月行李对照清单 · 双人版',
      exists: true,
    ),
    HiddenItem(
      path: 'reports/蜜月旅行/香格里拉拍照指南.html',
      title: '香格里拉拍照指南',
      exists: true,
    ),
    HiddenItem(
      path: 'reports/蜜月旅行/香格里拉藏服旅拍_momo参考.html',
      title: '我一定会再去一趟香格里拉',
      exists: true,
    ),
    HiddenItem(
      path: 'reports/项目面板/编排总览.html',
      title: '全部编排 · 小花手帐',
      exists: true,
    ),
    HiddenItem(
      path: 'reports/项目面板/面板.html',
      title: '项目面板 · 灯芯手帐',
      exists: true,
    ),
  ],
);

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
  final controller = ThemeController(
    theme: brightness == Brightness.dark ? ThemeChoice.dark : ThemeChoice.light,
  );
  final key = GlobalKey();
  await tester.pumpWidget(
    ThemeScope(
      controller: controller,
      child: MaterialApp(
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
                : HomeSkin.light.desk,
            body: SettingsPage(
              skin: brightness == Brightness.dark
                  ? HomeSkin.dark
                  : HomeSkin.light,
              dockClearance: 84,
              loadData: () async => _data(),
              readOnline: () async => true,
            ),
            bottomNavigationBar: AppDock(
              skin: brightness == Brightness.dark
                  ? HomeSkin.dark
                  : HanaSkin.lightChrome,
              current: 4,
              onPick: (_) {},
              hana: true,
              liquidGlass: true,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle(const Duration(milliseconds: 300));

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

  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  testWidgets('设置页 · 390 浅色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _render(
      tester,
      name: 'render-settings',
      brightness: Brightness.light,
      size: const Size(390, 844),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置页 · 390 深色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _render(
      tester,
      name: 'render-settings-dark',
      brightness: Brightness.dark,
      size: const Size(390, 844),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置页 · 360 浅色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _render(
      tester,
      name: 'render-settings-360',
      brightness: Brightness.light,
      size: const Size(360, 780),
    );
    expect(tester.takeException(), isNull);
  });
}
