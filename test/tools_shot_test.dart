import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/api.dart';
import 'package:lightwick_shell/app_dock.dart';
import 'package:lightwick_shell/theme.dart';
import 'package:lightwick_shell/tools_page.dart';

/// 工具页的离屏渲染：数据用本机 /api/reports 与 Token 快照、小说接口的真实返回值，
/// 只为在没有模拟器的机器上核对版式（真机截图要 KVM，见交付说明）。
const _cjk = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';
const _icons =
    '/home/yao/toolchains/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
const _out = '/home/yao/灯芯/日常/项目/小花手帐/交付物/Hana-Soft-Bento/work';

Future<ByteData> _bytes(String path) async =>
    ByteData.sublistView(await File(path).readAsBytes());

/// 测试环境默认字体会把字画成方块；kSansFallback 里的家族名各注册一份，
/// 否则仅设 fontFamilyFallback 的样式会落到 Ahem。
Future<void> _loadFonts() async {
  final loaders = <Future<void>>[
    for (final family in ['Shot', ...kSansFallback, kSerif, ...kSerifFallback])
      (FontLoader(family)..addFont(_bytes(_cjk))).load(),
    (FontLoader('MaterialIcons')..addFont(_bytes(_icons))).load(),
  ];
  await Future.wait(loaders);
}

HandData _data() => const HandData(
  hiddenCount: 0,
  groups: [
    HandGroup(
      name: '灯芯体检',
      items: [
        HandItem(
          title: '灯芯体检',
          path: 'reports/灯芯体检/灯芯体检.html',
          mtime: 1796087399000,
          size: 18335,
        ),
      ],
    ),
    HandGroup(
      name: 'Token面板',
      items: [
        HandItem(
          title: 'Token 用量面板',
          path: 'reports/Token面板/Token用量面板.html',
          mtime: 1796051089000,
          size: 56685,
        ),
      ],
    ),
    HandGroup(
      name: '股票面板',
      items: [
        HandItem(
          title: '股票面板 · 小花手帐',
          path: 'reports/股票面板/股票面板.html',
          mtime: 1796049110000,
          size: 73613,
        ),
        HandItem(
          title: '国电南瑞｜持仓与网格',
          path: 'reports/股票面板/国电南瑞-持仓与网格-20261128-1551.html',
          mtime: 1795852293000,
          size: 4917,
        ),
      ],
    ),
    HandGroup(
      name: '工程师面板',
      items: [
        HandItem(
          title: '工作台 · 工程师面板',
          path: 'reports/工程师面板/工作台.html',
          mtime: 1795940165000,
          size: 680,
        ),
      ],
    ),
    HandGroup(
      name: '便笺面板',
      items: [
        HandItem(
          title: '便笺本',
          path: 'reports/便笺面板/便笺本.html',
          mtime: 1795873531000,
          size: 43725,
        ),
      ],
    ),
    HandGroup(
      name: '小说',
      items: [
        HandItem(
          title: '小说下载 · 小花手帐',
          path: 'reports/小说/小说下载.html',
          mtime: 1795873531000,
          size: 12916,
        ),
      ],
    ),
    HandGroup(
      name: '收藏夹',
      items: [
        HandItem(
          title: '在手机上直接存 · 剪藏书签',
          path: 'reports/收藏夹/剪藏书签.html',
          mtime: 1795873531000,
          size: 5037,
        ),
        HandItem(
          title: '收藏夹',
          path: 'reports/收藏夹/收藏夹.html',
          mtime: 1795873531000,
          size: 52727,
        ),
      ],
    ),
    HandGroup(
      name: 'nocturne',
      items: [
        HandItem(
          title: 'Sanctum · 四扇门 · nocturne',
          path: 'reports/nocturne/Sanctum.html',
          mtime: 1795840004000,
          size: 14851,
        ),
        HandItem(
          title: '小花手帐 · 底部六个主入口',
          path: 'reports/nocturne/TopOptions.html',
          mtime: 1795840004000,
          size: 6337,
        ),
      ],
    ),
    HandGroup(
      name: '蜜月旅行',
      items: [
        HandItem(
          title: '云南蜜月 · 12 天手帐 · 实拍版',
          path: 'reports/蜜月旅行/云南手帐_12天_v6.html',
          mtime: 1795578397000,
          size: 2341678,
        ),
        HandItem(
          title: '香格里拉藏服旅拍 · 小荣参考',
          path: 'reports/蜜月旅行/香格里拉藏服旅拍_小荣参考.html',
          mtime: 1795578300000,
          size: 11170,
        ),
      ],
    ),
    HandGroup(
      name: '技能体检',
      items: [
        HandItem(
          title: '技能体检',
          path: 'reports/技能体检/技能体检.html',
          mtime: 1795578372000,
          size: 36358,
        ),
      ],
    ),
    HandGroup(
      name: '配置体检',
      items: [
        HandItem(
          title: '配置体检',
          path: 'reports/配置体检/配置体检.html',
          mtime: 1795578358000,
          size: 6769,
        ),
      ],
    ),
    HandGroup(
      name: '摄影笔记',
      items: [
        HandItem(
          title: '摄影笔记',
          path: 'reports/摄影笔记/摄影笔记.html',
          mtime: 1795578328000,
          size: 11371,
        ),
        HandItem(
          title: '拍摄策划',
          path: 'reports/摄影笔记/拍摄策划.html',
          mtime: 1795578258000,
          size: 8824,
        ),
        HandItem(
          title: '参考照片',
          path: 'reports/摄影笔记/参考照片.html',
          mtime: 1795561677000,
          size: 49733,
        ),
      ],
    ),
    HandGroup(
      name: '摩擦体检',
      items: [
        HandItem(
          title: '摩擦体检',
          path: 'reports/摩擦体检/摩擦体检.html',
          mtime: 1795578300000,
          size: 45709,
        ),
      ],
    ),
    HandGroup(
      name: 'UI改版',
      items: [
        HandItem(
          title: '现场记录 · 改造草图',
          path: 'reports/UI改版/工程师现场记录-改造草图.html',
          mtime: 1795578258000,
          size: 11416,
        ),
      ],
    ),
    HandGroup(
      name: '股票评级',
      items: [
        HandItem(
          title: '国电南瑞 建仓作战 2026-10-22',
          path: 'reports/股票评级/600406_国电南瑞_建仓作战_20261022.html',
          mtime: 1795578258000,
          size: 6470,
        ),
        HandItem(
          title: '药明康德 季报设防 2026-10-23',
          path: 'reports/股票评级/603259_药明康德_季报设防_20261023.html',
          mtime: 1795578258000,
          size: 8625,
        ),
      ],
    ),
    HandGroup(
      name: '摄影策划',
      items: [
        HandItem(
          title: '拍摄策划 · 共饮此秋 阳澄湖',
          path: 'reports/摄影策划/摄影策划-阳澄湖秋日.html',
          mtime: 1795564308000,
          size: 723686,
        ),
        HandItem(
          title: '拍摄策划书 · 一页纸',
          path: 'reports/摄影策划/摄影策划书模板.html',
          mtime: 1795564308000,
          size: 15898,
        ),
      ],
    ),
    HandGroup(
      name: '项目面板',
      items: [
        HandItem(
          title: '项目面板',
          path: 'reports/项目面板/项目面板.html',
          mtime: 1795561677000,
          size: 920,
        ),
      ],
    ),
    HandGroup(
      name: '照片墙',
      items: [
        HandItem(
          title: '照片墙 · 小花手帐',
          path: 'reports/照片墙/照片墙.html',
          mtime: 1795540565000,
          size: 1189154,
        ),
      ],
    ),
  ],
);

ToolStats _stats() => ToolStats(
  todayTokens: 3685608,
  novelCount: 3,
  generatedAt: DateTime(2026, 12, 1, 21, 56),
);

Widget _page(Key key, Brightness brightness) {
  final base = buildTheme(brightness);
  final skin = brightness == Brightness.dark
      ? HomeSkin.dark
      : HanaSkin.lightChrome;
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: base.copyWith(
      textTheme: base.textTheme.apply(fontFamily: 'Shot'),
      primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Shot'),
    ),
    home: RepaintBoundary(
      key: key,
      child: Scaffold(
        backgroundColor: skin.desk,
        body: ToolsPage(
          skin: skin,
          data: _data(),
          stats: _stats(),
          onOpen: (_, _) {},
          dockClearance: 84,
        ),
        bottomNavigationBar: AppDock(
          skin: skin,
          current: 3,
          onPick: (_) {},
          hana: true,
          liquidGlass: true,
        ),
      ),
    ),
  );
}

Future<void> _shot(
  WidgetTester tester,
  String name, {
  Brightness brightness = Brightness.light,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final key = GlobalKey();
  await tester.pumpWidget(_page(key, brightness));
  await tester.pumpAndSettle();
  // 小狗插画是 asset，测试里要手工预热，否则截出来是空白。
  await tester.runAsync(
    () => precacheImage(
      const AssetImage('assets/art/hana-welcome.webp'),
      key.currentContext!,
    ),
  );
  await tester.pumpAndSettle();

  // 截图与写盘走 runAsync：直接 await 会把测试进程卡在收尾阶段。
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$_out/$name').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('工具页 · 390 浅色', (tester) async {
    await _shot(tester, 'render-tools.png');
  });

  testWidgets('工具页 · 390 深色', (tester) async {
    await _shot(tester, 'render-tools-dark.png', brightness: Brightness.dark);
  });

  testWidgets('工具页 · 360 浅色', (tester) async {
    await _shot(tester, 'render-tools-360.png', size: const Size(360, 780));
  });
}
