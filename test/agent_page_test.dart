import 'dart:convert';
import 'dart:io';

import 'package:dart_agent_core/dart_agent_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/agent_material.dart';
import 'package:lightwick_shell/agent/agent_page.dart';
import 'package:lightwick_shell/agent/memory_client.dart';
import 'package:lightwick_shell/agent/models.dart';
import 'package:lightwick_shell/agent/memory_sheet.dart';
import 'package:lightwick_shell/agent/sessions.dart';
import 'package:lightwick_shell/theme.dart';

/// Conduit 的弹层是实心白卡，不再整张糊玻璃：只查面板本身。
void expectSheet(WidgetTester tester, String title) {
  final surface = find.ancestor(
    of: find.text(title),
    matching: find.byType(ConduitPanel),
  );
  expect(surface, findsOneWidget);
  expect(
    find.descendant(of: surface, matching: find.byType(BackdropFilter)),
    findsNothing,
  );
}

class _MemoryFixture extends MemoryClient {
  _MemoryFixture() : super(baseUrl: 'https://example.invalid', token: '');

  @override
  Future<List<MemoryFact>> list({
    int limit = 200,
    bool includeDropped = false,
  }) async => const [MemoryFact(id: 'fixture', text: '周末留给自己')];

  @override
  Future<MemoryHistory?> history(String id) async => const MemoryHistory(
    text: '周末留给自己',
    status: 'active',
    versions: [
      MemoryVersion(
        action: 'superseded',
        at: '2026-11-30 10:24',
        text: '周末不写作业',
      ),
    ],
  );
}

/// 「小助手」页面的回归测试。
///
/// 2026-11-26 真机白屏的根因：这个文件原来 import 了 material_ui，
/// TextField / showDialog 找的是 material_ui 的 MaterialLocalizations，
/// 而 App 根上的 MaterialApp 来自 flutter/material，release 下取不到就抛异常，
/// 整块被 ErrorWidget（灰底）盖住。
void main() {
  final dir =
      '${Directory.current.path}${Platform.pathSeparator}build'
      '${Platform.pathSeparator}tmp_agent_test';

  setUpAll(() {
    Directory(dir).createSync(recursive: true);
  });

  tearDownAll(() {
    try {
      Directory(dir).deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('小助手浅深色能启动，保留模型选择器和对话列表', (tester) async {
    // 按真机竖屏尺寸跑，页头加模型药丸后如果有横向溢出这里会报出来。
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
    // 启动里的文件 I/O 是真的异步，要在 fake-async 之外等它跑完。
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    });
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('model-pill')), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    // 模型不再挤在页头第二行（Conduit 的胶囊只写标题），点标题开选择器。
    // 测试环境拉不到 /api/agent/models，清单里只有兜底那一个，
    // 点了不会改档，也不会写 model.txt。
    await tester.tap(find.byKey(const Key('model-pill')));
    await tester.pumpAndSettle();
    expectSheet(tester, '用哪个模型');
    final picker = find.ancestor(
      of: find.text('用哪个模型'),
      matching: find.byType(ConduitPanel),
    );
    expect(
      tester.widget<ConduitOption>(find.byType(ConduitOption)).selected,
      isTrue,
    );
    expect(
      find.descendant(of: picker, matching: find.text('gpt-6.2-sol')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(of: picker, matching: find.text('gpt-6.2-sol')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('用哪个模型'), findsNothing);

    // 对话列表收进了页头右边那颗「更多」。
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('对话列表'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // 现在是左侧抽屉，不再是中间的玻璃弹层。
    expect(find.byType(Drawer), findsOneWidget);
    expect(
      find.descendant(of: find.byType(Drawer), matching: find.text('对话')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.byType(ConduitOption),
      ),
      findsWidgets,
    );

    // 收起抽屉，切到小屏深色并模拟软键盘。输入框/发送仍在屏内。
    Navigator.of(tester.element(find.byType(Drawer))).pop();
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(320 * 3, 667 * 3);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280 * 3);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(theme: buildTheme(Brightness.dark), home: const AgentPage()),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(
      tester.getRect(find.byTooltip('发送')).bottom,
      lessThanOrEqualTo(667 - 280),
    );
    expect(tester.takeException(), isNull);
    // 小屏深色且键盘占位时，浮层仍整体在键盘上方。
    await tester.tap(find.byKey(const Key('model-pill')));
    await tester.pumpAndSettle();
    expectSheet(tester, '用哪个模型');
    final darkPicker = find.ancestor(
      of: find.text('用哪个模型'),
      matching: find.byType(ConduitPanel),
    );
    final darkOption = find.descendant(
      of: darkPicker,
      matching: find.text('gpt-6.2-sol'),
    );
    expect(
      tester.getBottomLeft(darkOption).dy,
      lessThan(667 - 280),
    );
    await tester.tap(darkOption);
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    final send = find.byTooltip('发送');
    // 加号在 2026-12-03 从「新对话」改成「发张图」；2026-12-05 起也能发文件。
    final add = find.byTooltip('图片或文件');
    final inputRect = tester.getRect(input);
    final sendRect = tester.getRect(send);
    expect(inputRect.overlaps(sendRect), isFalse);
    // Conduit 起输入坞收成一行：发送键贴在输入框右侧，同一行。
    expect(sendRect.left, greaterThanOrEqualTo(inputRect.right - 2));
    expect((sendRect.center.dy - inputRect.center.dy).abs(), lessThan(18));
    expect(sendRect.right, greaterThan(390 / 2));
    InkWell control(Finder tooltip) => tester.widget<InkWell>(
      find.descendant(of: tooltip, matching: find.byType(InkWell)).first,
    );
    expect(control(send).onTap, isNull);
    await tester.enterText(input, '   ');
    await tester.pump();
    expect(control(send).onTap, isNull);
    await tester.enterText(input, '第一行\n第二行');
    await tester.pump();
    expect(control(send).onTap, isNotNull);
    // 加号现在只管发图：有字没字都点得开（2026-12-03 起不再是「新对话」）。
    expect(control(add).onTap, isNotNull);
    expect(
      tester.widget<TextField>(input).textInputAction,
      TextInputAction.newline,
    );

    // 长自然换行草稿最多占三行，继续输入在框内滚动，按钮仍高于键盘。
    final longDraft = List.filled(90, '小').join();
    await tester.enterText(input, longDraft);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).maxLines, 3);
    expect(tester.widget<TextField>(input).controller!.text, longDraft);
    expect(tester.getRect(input).height, lessThan(100));
    expect(tester.getRect(input).bottom, lessThanOrEqualTo(667 - 280));
    expect(
      tester.getRect(find.byTooltip('发送')).bottom,
      lessThanOrEqualTo(667 - 280),
    );
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(seconds: 60)));

  for (final brightness in Brightness.values) {
    testWidgets('记忆和改动历史共用磨砂样式（$brightness）', (tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = _MemoryFixture();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showMemorySheet(context, client: fixture),
                child: const Text('打开记忆'),
              ),
            ),
          ),
        ),
      );
      final skin = brightness == Brightness.dark
          ? ConduitSkin.dark
          : ConduitSkin.light;
      await tester.tap(find.text('打开记忆'));
      await tester.pumpAndSettle();
      expectSheet(tester, '记着的事');
      await tester.tap(find.byTooltip('改过几次'));
      await tester.pumpAndSettle();
      expectSheet(tester, '这条是怎么变的');
      expect(find.text('周末不写作业'), findsOneWidget);
      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();
      expectSheet(tester, '记着的事');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('键盘打开保留最后一条，上滑读历史不会跳回', (tester) async {
    final fixture = '$dir/history';
    const id = 'keyboard-history';
    await tester.runAsync(() async {
      final store = SessionStore('$fixture/agent');
      final state = AgentState(sessionId: id);
      for (var i = 0; i < 22; i++) {
        state.history.messages.add(UserMessage.text('看看第 $i 项'));
        state.history.messages.add(
          ModelMessage(model: 'test', textOutput: '这是第 $i 项的回复。'),
        );
      }
      await FileStateStorage('$fixture/agent').save(state);
      store.save([
        ChatSession(id: id, title: '测试对话', updated: 1, profile: 'work'),
      ], current: id);
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.lightwick.handbook/paths'),
          (_) async => fixture,
        );
    await tester.pumpWidget(MaterialApp(home: const AgentPage()));
    final list = find.byWidgetPredicate(
      (w) => w is ListView && w.controller != null,
    );
    // FileStateStorage 有两层真实 I/O（exists/read），各自接回 tester 的
    // fake-async 队列；交替放行 I/O 和 pump，而不是只在外面等一次。
    for (var attempt = 0; attempt < 16 && list.evaluate().isEmpty; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    }
    await tester.pumpAndSettle();
    expect(list, findsOneWidget, reason: '离线测试历史应先加载完毕');
    final controller = tester.widget<ListView>(list).controller!;
    final reply = find.text('这是第 21 项的回复。');
    final input = find.byType(TextField);
    expect(reply.hitTestable(), findsOneWidget);
    expect(find.text('sotto voce'), findsNothing);
    await tester.tap(input);
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(controller.position.extentAfter, lessThan(2));
    expect(
      tester.getBottomLeft(reply).dy,
      lessThan(tester.getTopLeft(input).dy),
    );

    await tester.drag(list, const Offset(0, 185));
    await tester.pumpAndSettle();
    expect(controller.position.extentAfter, greaterThan(44));
    tester.view.viewInsets = const FakeViewPadding(bottom: 270);
    await tester.pumpAndSettle();
    expect(controller.position.extentAfter, greaterThan(44));
    await tester.tap(find.byTooltip('回到最新消息'));
    await tester.pumpAndSettle();
    expect(controller.position.extentAfter, lessThan(2));
    expect(reply.hitTestable(), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('对话列表'));
    await tester.pumpAndSettle();
    await tester.longPress(
      find.descendant(
        of: find.byType(ConduitOption),
        matching: find.text('测试对话'),
      ),
    );
    await tester.pumpAndSettle();
    expectSheet(tester, '删掉这个对话？');
    await tester.tap(find.text('算了'));
    await tester.pumpAndSettle();
    // 长按删是会先把抽屉收起来的，重新拉开确认那条还在。
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('对话列表'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(Drawer), matching: find.text('测试对话')),
      findsOneWidget,
    );
    Navigator.of(tester.element(find.byType(Drawer))).pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('换模型只改这一串对话，新对话跟着默认走', (tester) async {
    final box =
        '${Directory.current.path}${Platform.pathSeparator}build'
        '${Platform.pathSeparator}tmp_agent_model';
    Directory(box).createSync(recursive: true);
    addTearDown(() {
      try {
        Directory(box).deleteSync(recursive: true);
      } catch (_) {}
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.lightwick.handbook/paths'),
          (call) async => call.method == 'filesDir' ? box : null,
        );
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const rows = [
      AgentModel(id: 'work/gpt-6.2-sol', label: 'gpt-6.2-sol', provider: '赛奈云'),
      AgentModel(
        id: 'work/gpt-6.1-terra',
        label: 'gpt-6.1-terra',
        provider: '赛奈云',
      ),
      // 纯聊天模型不该进选择器：工具跑在手机上，选了也翻不了手帐。
      AgentModel(
        id: 'claude/claude-opus-5',
        label: 'claude-opus-5',
        provider: 'Anthropic',
        tools: false,
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const AgentPage(models: rows),
      ),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 1200));
    });
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('model-pill')));
    await tester.pumpAndSettle();
    // 按厂商分组：组头一行，纯聊天那条不出现。
    expect(find.text('赛奈云'), findsOneWidget);
    expect(find.text('claude-opus-5'), findsNothing);

    await tester.tap(find.text('gpt-6.1-terra'));
    await tester.pumpAndSettle();
    expect(find.text('用哪个模型'), findsNothing);

    // 记进了这串对话：索引里当前会话的 model 换成了新的。
    final index = jsonDecode(
      File('$box/agent/sessions.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final current = index['current'] as String;
    final row = (index['list'] as List).cast<Map<String, dynamic>>().firstWhere(
      (r) => r['id'] == current,
    );
    expect(row['model'], 'work/gpt-6.1-terra');

    // 新对话沿用选过的那只（记在手机里，重启也还在）。
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('对话列表'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '新对话'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model-pill')));
    await tester.pumpAndSettle();
    final selected = tester
        .widgetList<ConduitOption>(find.byType(ConduitOption))
        .firstWhere((row) => row.selected);
    expect(selected.label, 'gpt-6.1-terra');
    expect(tester.takeException(), isNull);
  });

  testWidgets('点了发送真的把话发出去（v0.31.1 修「点按钮没反应」）', (tester) async {
    final box = '$dir/send';
    Directory(box).createSync(recursive: true);
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.lightwick.handbook/paths'),
          (call) async => call.method == 'filesDir' ? box : null,
        );
    await tester.pumpWidget(
      MaterialApp(theme: buildTheme(Brightness.light), home: const AgentPage()),
    );
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 1200));
    });
    await tester.pumpAndSettle();

    final input = find.byType(TextField);
    await tester.enterText(input, '在吗');
    await tester.pump();
    await tester.tap(find.byTooltip('发送'));
    await tester.pump();
    // 发出去的第一件事：她说的话落进对话，输入框清空。
    // 0.31.0 的 _send() 里有一句「agent == null 就 return」，换成内核后
    // _agent 永远是 null，于是点下去什么都不发生——这一句就是防它的。
    final chat = find.byWidgetPredicate(
      (w) => w is ListView && w.controller != null,
    );
    expect(
      find.descendant(of: chat, matching: find.text('在吗')),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);

    // 测试环境没有内核（HttpOverrides 一律回 400），这句会落成一条
    // 「没跑完」的回复——正好证明真的走到了请求那一步，没被静默吞掉。
    for (var i = 0; i < 60; i++) {
      if (find
          .descendant(of: chat, matching: find.textContaining('再发一次'))
          .evaluate()
          .isNotEmpty) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      find.descendant(of: chat, matching: find.textContaining('再发一次')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chat, matching: find.text('在吗')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(seconds: 60)));
}
