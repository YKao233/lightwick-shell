import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/hand_markdown.dart';
import 'package:lightwick_shell/theme.dart';

const _text = '''
## 本周完成

把 **股票复盘** 补完了，顺手改了 `weekly.md` 的标题。

- 周四的复盘：加了三行结论
- 云南路书：两晚住宿还空着

> 下周别再把「下周计划」留空。

```dart
final plan = '三行';
```

| 项目 | 状态 |
| --- | --- |
| 复盘 | 好 |
''';

Widget _host(TextStyle base, TextStyle serif) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: HandMarkdown(
        text: _text,
        base: base,
        serif: serif,
        accent: const Color(0xFF8C3D62),
        muted: const Color(0xFF635B74),
        codeBg: const Color(0xFFF7F2EE),
        rule: const Color(0xFFE3DAD2),
      ),
    ),
  ),
);

void main() {
  testWidgets('markdown 的标题、列表、引用、代码块、表格都排出来', (tester) async {
    const base = TextStyle(fontSize: 15, height: 1.78);
    final serif = base.copyWith(fontWeight: FontWeight.w600);
    await tester.pumpWidget(_host(base, serif));
    await tester.pumpAndSettle();

    Finder rich(String s) => find.textContaining(s, findRichText: true);

    expect(rich('本周完成'), findsWidgets);
    expect(rich('股票复盘'), findsWidgets);
    expect(rich('加了三行结论'), findsWidgets);
    expect(rich('下周别再把'), findsWidgets);
    expect(rich('项目'), findsWidgets);

    // 代码块是单独一块等宽文字，不是行内片段。
    expect(find.textContaining('final plan'), findsWidgets);
    // 引用、列表、表格各自成了块，正文不只是一个大段落。
    expect(find.byType(SelectableText), findsAtLeastNWidgets(6));
  });

  testWidgets('半截 markdown（流式中）不崩', (tester) async {
    const base = TextStyle(fontSize: 15);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HandMarkdown(
            text: '## 写到一半\n\n- 第一\n- 第二 **还没闭合',
            base: base,
            serif: base,
            accent: Colors.purple,
            muted: Colors.grey,
            codeBg: Colors.black12,
            rule: Colors.black12,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('写到一半', findRichText: true), findsWidgets);
  });
}
