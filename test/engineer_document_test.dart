import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/engineer/client.dart';
import 'package:lightwick_shell/engineer/document.dart';

class _DocumentClient extends EngineerClient {
  _DocumentClient(this.load)
    : super(base: Uri.parse('https://journal.example/'), key: 'fake-key');

  final Future<String> Function(String path) load;

  @override
  Future<String> getDocument(String path) => load(path);
}

void main() {
  const path = '/reports/工程师面板/WLI放板.html';
  const original = '打开原网页';

  Future<void> show(
    WidgetTester tester,
    _DocumentClient client, {
    Brightness brightness = Brightness.light,
    VoidCallback? onLegacy,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: EngineerDocumentPage(
          client: client,
          title: '档案标题',
          path: path,
          openLegacy: onLegacy ?? () {},
        ),
      ),
    );
    await tester.pump();
  }

  for (final brightness in Brightness.values) {
    testWidgets('reads no-main card on a narrow ${brightness.name} screen', (
      tester,
    ) async {
      var opened = 0;
      final client = _DocumentClient((requested) async {
        expect(requested, path);
        return '''
<body><div class="page">
  <header class="doc-head"><h1>放板作业卡</h1></header>
  <div class="claim"><strong>只管放板。</strong><br>不改<span>原文</span>。</div>
  <nav class="toc">网页目录</nav>
  <div id="card-bar">网页工具栏</div>
  <script>throw '执行脚本';</script>
  <section><div class="sec-head"><span class="sec-num">01</span><h2>量程</h2></div>
    <table><thead><tr><th>转速</th><th>满量程</th><th>主剂</th><th>硬化剂</th><th>混合后</th></tr></thead>
    <tbody><tr><td>100 rpm</td><td>32000 cP</td><td>26.6%</td><td>36.2%</td><td>18.8%</td></tr></tbody></table>
  </section>
  <footer><b>来源</b>　现场照片</footer>
</div></body>
''';
      });
      await show(
        tester,
        client,
        brightness: brightness,
        onLegacy: () => opened++,
      );
      expect(find.text('放板作业卡'), findsOneWidget);
      expect(find.text('档案标题'), findsNothing);
      final claim = find.text('只管放板。\n不改原文。');
      expect(claim, findsOneWidget);
      final claimText = tester.widget<Text>(claim);
      final styled = (claimText.textSpan! as TextSpan).children!.first;
      expect(styled.style?.fontWeight, FontWeight.w700);
      expect(find.text('网页目录'), findsNothing);
      expect(find.text('网页工具栏'), findsNothing);
      expect(find.textContaining('执行脚本'), findsNothing);
      expect(find.text('横向滚动查看完整表格'), findsOneWidget);
      expect(find.byType(Table), findsOneWidget);
      expect(find.text('来源　现场照片'), findsOneWidget);
      expect(
        tester.getSize(find.byTooltip(original)).shortestSide,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(find.byTooltip(original));
      expect(opened, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('reads main, blocks cross-origin photos and inert links', (
    tester,
  ) async {
    await show(
      tester,
      _DocumentClient(
        (_) async => '''
    <body><p>不是正文</p><main class="note">
      <h1>材料判断</h1>
      <dl><div><dt>压力</dt><dd>&gt;100 μm</dd></div></dl>
      <img src="https://offsite.example/photo.png" alt="非本站原图">
      <p><a href="javascript:alert('unsafe')">不安全链接文字</a></p>
      <p><a href="source.pdf">来源文件</a></p>
    </main></body>
    ''',
      ),
    );
    expect(find.text('不是正文'), findsNothing);
    expect(find.text('材料判断'), findsOneWidget);
    expect(find.text('>100 μm'), findsOneWidget);
    expect(find.text('非本站原图（图片未加载）'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(find.widgetWithText(TextButton, '不安全链接文字'), findsNothing);
    expect(find.text('不安全链接文字'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '来源文件'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      Uri.parse('https://journal.example$path')
          .resolve('source.pdf')
          .toString(),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('read failures can be retried without opening legacy', (
    tester,
  ) async {
    var attempts = 0;
    var opened = 0;
    final client = _DocumentClient((_) async {
      if (++attempts == 1) throw StateError('private diagnostic');
      return '<body><p>重试后正文</p></body>';
    });
    await show(tester, client, onLegacy: () => opened++);
    expect(find.textContaining('无法读取原件'), findsOneWidget);
    expect(find.textContaining('private diagnostic'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump();
    expect(attempts, 2);
    expect(opened, 0);
    expect(find.text('档案标题'), findsOneWidget);
    expect(find.text('重试后正文'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
