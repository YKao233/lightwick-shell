// 设置页交互回归：外观/配色真的改到 controller、隐藏列表能打开、
// 复制服务地址有回执，窄屏大字深色不裁内容。
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/api.dart';
import 'package:lightwick_shell/settings_page.dart';
import 'package:lightwick_shell/theme.dart';
import 'package:lightwick_shell/theme_controller.dart';

HandData _data() => const HandData(
  hiddenCount: 2,
  groups: [],
  hidden: [
    HiddenItem(path: 'reports/a.html', title: '一张手帐', exists: true),
    HiddenItem(path: 'reports/b.html', title: '另一张手帐', exists: true),
  ],
);

Future<ThemeController> _pump(
  WidgetTester tester, {
  Brightness brightness = Brightness.light,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  // 剪贴板走 platform 通道，测试里给它一个应答，否则 await 会一直挂着。
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  final controller = ThemeController();
  await tester.pumpWidget(
    ThemeScope(
      controller: controller,
      child: MaterialApp(
        theme: buildTheme(brightness),
        home: Scaffold(
          body: SettingsPage(
            skin: brightness == Brightness.dark ? HomeSkin.dark : HomeSkin.light,
            loadData: () async => _data(),
            readOnline: () async => false,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  testWidgets('四组卡片与真实数据都在', (tester) async {
    await _pump(tester);
    for (final text in ['设置', '外观', '配色', '设备', '数据', '连接', '台式机', '同步列表']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('2 项，可随时放回'), findsOneWidget);
    expect(find.text('已关机 · 可以叫醒'), findsOneWidget);
    expect(find.text('只影响这台手机'), findsOneWidget);
  });

  testWidgets('点暗色真的改主题，点配色真的换皮', (tester) async {
    final c = await _pump(tester);
    await tester.tap(find.text('暗色'));
    await tester.pumpAndSettle();
    expect(c.theme, ThemeChoice.dark);

    final skin = SkinSpec.all.last;
    await tester.tap(find.text(skin.name));
    await tester.pumpAndSettle();
    expect(c.skin, skin.id);
  });

  testWidgets('已隐藏的手帐点开是放回列表，点复制有回执', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();
    expect(find.text('一张手帐'), findsOneWidget);
    expect(find.text('放回'), findsNWidgets(2));
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('复制'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('已复制服务地址'), findsOneWidget);
  });

  testWidgets('320 宽、大字、深色都不裁内容', (tester) async {
    tester.view.physicalSize = const Size(320, 700) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final controller = ThemeController(theme: ThemeChoice.dark);
    await tester.pumpWidget(
      ThemeScope(
        controller: controller,
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.65)),
            child: child!,
          ),
          home: Scaffold(
            body: SettingsPage(
              skin: HomeSkin.dark,
              loadData: () async => _data(),
              readOnline: () async => false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('同步列表').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
