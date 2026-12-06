// 对话排版离屏截图：圆头像 + 小花署名行 + 助手去气泡衬线正文 + 卡片式输入坞。
// 走真实的 AgentPage，不是另画一份仿的——排错了这里就能看出来。
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dart_agent_core/dart_agent_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/agent_page.dart';
import 'package:lightwick_shell/agent/models.dart';
import 'package:lightwick_shell/theme.dart';

const _out = '/home/yao/灯芯/日常/项目/小花手帐/交付物/对话排版-20261202';
const _cjk = '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc';
const _serif = '/usr/share/fonts/opentype/noto/NotoSerifCJK-Regular.ttc';
const _icons =
    '/home/yao/flutter-sdk-rw/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';

Future<ByteData> _bytes(String path) async =>
    ByteData.view((await File(path).readAsBytes()).buffer);

Future<void> _loadFonts() async {
  kSans = 'Roboto';
  final shot = FontLoader('Shot')..addFont(_bytes(_cjk));
  final roboto = FontLoader('Roboto')..addFont(_bytes(_cjk));
  final sans = FontLoader('Noto Sans CJK SC')..addFont(_bytes(_cjk));
  final sansSc = FontLoader('Noto Sans SC')..addFont(_bytes(_cjk));
  final serif = FontLoader('Noto Serif CJK SC')..addFont(_bytes(_serif));
  final icons = FontLoader('MaterialIcons')..addFont(_bytes(_icons));
  await Future.wait([
    shot.load(),
    roboto.load(),
    sans.load(),
    sansSc.load(),
    serif.load(),
    icons.load(),
  ]);
}

int _at(int hour, int minute) => DateTime(
  2026,
  12,
  2,
  hour,
  minute,
).microsecondsSinceEpoch;

/// 造一份像真机上的会话：两问两答，时间对得上。
Future<void> _seed(String dir) async {
  final agentDir = Directory('$dir/agent')..createSync(recursive: true);
  final state = AgentState(
    sessionId: 'demo',
    history: AgentMessageHistory(
      messages: [
        UserMessage([TextPart('帮我把这周的复盘理一下，便笺里没做完的也一起看看。')], timestamp: _at(14, 3)),
        ModelMessage(
          textOutput:
              '九条里三件还悬着：\n\n'
              '1. 周四的股票复盘，写到一半就停了。\n'
              '2. 云南路书还差两晚住宿没定。\n'
              '3. 周报的「下周计划」是空的。\n\n'
              '另外两件不着急，阳台那组照片和银杏的笔记，等你有空再说。',
          model: 'gpt-6.2-sol',
          timestamp: _at(14, 3),
        ),
        UserMessage([TextPart('先把周报补完吧。')], timestamp: _at(14, 5)),
        ModelMessage(
          textOutput:
              '写着呢，先把这周做成的两件事补进去。\n\n'
              '## 本周完成\n\n'
              '- **周四的复盘**：结论补了三行\n'
              '- 阳台那组照片：选了两张\n\n'
              '## 下周计划\n\n'
              '1. 周四的股票复盘收个尾\n'
              '2. 云南路书的两晚住宿\n'
              '3. 银杏那篇写一半\n\n'
              '> 「下周计划」那格留 `TBD` 会被我拎出来的。',
          model: 'gpt-6.2-sol',
          timestamp: _at(14, 5),
        ),
      ],
    ),
  );
  await FileStateStorage(agentDir.path).save(state);
  File('${agentDir.path}/sessions.json').writeAsStringSync(
    jsonEncode({
      'version': 1,
      'current': 'demo',
      'list': [
        {
          'id': 'demo',
          'title': '周报复盘',
          'updated': DateTime(2026, 12, 2, 14, 5).millisecondsSinceEpoch,
          'profile': 'work',
          'model': 'work/gpt-6.2-sol',
          'count': 4,
        },
      ],
    }),
  );
  File('${agentDir.path}/model.txt').writeAsStringSync('work/gpt-6.2-sol');
}

Future<void> _sottoShot(
  WidgetTester tester, {
  required String dir,
  required Brightness brightness,
  required String name,
  String? draft,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('com.lightwick.handbook/paths'),
        (call) async => call.method == 'filesDir' ? dir : null,
      );

  final key = GlobalKey();
  await tester.runAsync(() async {
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(brightness).copyWith(
        textTheme: buildTheme(
          brightness,
        ).textTheme.apply(fontFamily: 'Noto Sans CJK SC'),
      ),
      builder: (ctx, child) => RepaintBoundary(key: key, child: child),
      home: const AgentPage(
        models: [
          AgentModel(
            id: 'work/gpt-6.2-sol',
            label: 'gpt-6.2-sol',
            provider: '赛奈云',
            note: '能翻手帐',
          ),
        ],
      ),
    ),
  );
  await tester.pump();
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  });
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pumpAndSettle();
  }

  // 回答变长了，第一句可能被顶出屏幕：先拽回顶上再找，顺带验证 markdown 正文。
  await tester.drag(find.byType(ListView).first, const Offset(0, 1600));
  await tester.pumpAndSettle();
  expect(find.textContaining('复盘理一下', findRichText: true), findsOneWidget);
  await tester.drag(find.byType(ListView).first, const Offset(0, -1600));
  await tester.pumpAndSettle();
  if (draft != null) {
    await tester.enterText(find.byType(TextField), draft);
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
  final dir = '${Directory.current.path}/build/tmp_sotto_shot';

  setUpAll(() async {
    Directory(dir).createSync(recursive: true);
    await _seed(dir);
  });
  tearDownAll(() {
    try {
      Directory(dir).deleteSync(recursive: true);
    } catch (_) {}
  });

  test('预置的会话能读回来', () async {
    final file = File('$dir/agent/demo.json');
    expect(file.existsSync(), isTrue);
    final state = await FileStateStorage('$dir/agent').loadOrCreate('demo', null);
    expect(state.history.messages.length, 4);
    final t = state.history.messages
        .map((m) => m is ModelMessage ? (m.textOutput ?? '') : '')
        .join();
    // ignore: avoid_print
    print('TEXT=${t.runes.map((r) => r.toRadixString(16)).join(",")}');
    // ignore: avoid_print
    print('HAS_BEN=${t.contains('本')} HAS_SHI=${t.contains('是')}');
  });

  testWidgets('对话排版 · 浅色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _sottoShot(
      tester,
      dir: dir,
      brightness: Brightness.light,
      name: 'chat-light',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('对话排版 · 深色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _sottoShot(
      tester,
      dir: dir,
      brightness: Brightness.dark,
      name: 'chat-dark',
    );
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('三行草稿输入坞 · $brightness', (tester) async {
      await tester.runAsync(_loadFonts);
      await _sottoShot(
        tester,
        dir: dir,
        brightness: brightness,
        name: 'composer-draft-0.38.1-${brightness.name}',
        draft: '我想确认一下这件事：如果今天先把卡片做完，明天是不是就能把剩下的安排轻松一点？',
      );
      expect(tester.takeException(), isNull);
    });
  }
}
