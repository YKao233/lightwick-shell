// 小助手模型选择器离屏渲染：跑真实 AgentPage，把分组后的选择器拍成 PNG。
// 模型清单取自 2026-12-02 本机 /api/agent/models 实返回的 12 条，不虚构。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/agent_page.dart';
import 'package:lightwick_shell/agent/models.dart';
import 'package:lightwick_shell/theme.dart';

const _out = '/home/yao/灯芯/日常/项目/小花手帐/交付物/模型目录-20261201';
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
  // 小助手的标题/药丸走衬线（kSerif），测试里得按家名注册，不然中文是方块。
  final serif = FontLoader('Noto Serif CJK SC')..addFont(_bytes(_serif));
  // 正文 sansStyle 现在点名 'Noto Sans CJK SC'，不注册族名就是方块。
  final sans = FontLoader('Noto Sans CJK SC')..addFont(_bytes(_cjk));
  final sans2 = FontLoader('Noto Sans SC')..addFont(_bytes(_cjk));
  final icons = FontLoader('MaterialIcons')..addFont(_bytes(_icons));
  await Future.wait([
    shot.load(),
    roboto.load(),
    serif.load(),
    sans.load(),
    sans2.load(),
    icons.load(),
  ]);
}

AgentModel _m(String id, String label, String provider, {bool ready = true, String note = '', bool tools = true}) =>
    AgentModel(id: id, label: label, provider: provider, ready: ready, note: note, tools: tools);

const _models = [
  AgentModel(id: 'work/gpt-6.2-sol', label: 'gpt-6.2-sol', provider: '赛奈云'),
  AgentModel(id: 'work/gpt-6.2-astra', label: 'gpt-6.2-astra', provider: '赛奈云'),
  AgentModel(id: 'work/gpt-6.1-sol', label: 'gpt-6.1-sol', provider: '赛奈云'),
  AgentModel(id: 'work/gpt-6.1-terra', label: 'gpt-6.1-terra', provider: '赛奈云'),
  AgentModel(id: 'work/gpt-6-sol', label: 'gpt-6-sol', provider: '赛奈云'),
  AgentModel(id: 'work/gpt-6-astra', label: 'gpt-6-astra', provider: '赛奈云'),
  AgentModel(id: 'work/gpt-5.6-terra', label: 'gpt-5.6-terra', provider: '赛奈云'),
  AgentModel(id: 'work/gpt-5.6-sol', label: 'gpt-5.6-sol', provider: '赛奈云'),
  AgentModel(id: 'gpt/gpt-6.2-sol', label: 'gpt-6.2-sol', provider: 'ChatGPT', tools: false),
  AgentModel(id: 'claude/claude-sonnet-5-5', label: 'claude-sonnet-5-5', provider: 'Anthropic', note: '长文和推理稳，说话慢一点', tools: false),
  AgentModel(id: 'claude/claude-opus-5', label: 'claude-opus-5', provider: 'Anthropic', note: '长文和推理稳，说话慢一点', tools: false),
  AgentModel(id: 'gemini/gemini-3.1-pro', label: 'gemini-3.1-pro', provider: 'Google', note: '想得快，回得也快', tools: false),
];

Future<void> _shot(
  WidgetTester tester, {
  required Brightness brightness,
  required String name,
}) async {
  final dir = '${Directory.current.path}${Platform.pathSeparator}build'
      '${Platform.pathSeparator}tmp_agent_shot';
  Directory(dir).createSync(recursive: true);
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('com.lightwick.handbook/paths'),
        (call) async => call.method == 'filesDir' ? dir : null,
      );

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
      home: const AgentPage(models: _models),
    ),
  );
  await tester.pump();
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 1200));
  });
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('model-pill')));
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
  try {
    Directory(dir).deleteSync(recursive: true);
  } catch (_) {}
}

void main() {
  testWidgets('模型选择器 · 390 浅色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _shot(tester, brightness: Brightness.light, name: 'shell-picker-light');
    expect(tester.takeException(), isNull);
  });

  testWidgets('模型选择器 · 390 深色', (tester) async {
    await tester.runAsync(_loadFonts);
    await _shot(tester, brightness: Brightness.dark, name: 'shell-picker-dark');
    expect(tester.takeException(), isNull);
  });
}
