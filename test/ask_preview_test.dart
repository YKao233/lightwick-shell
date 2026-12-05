import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lightwick_shell/agent/ask_preview.dart';

void main() {
  testWidgets('确认条的长预览有高度上限，内容在里面滚，不出 overflow', (tester) async {
    final long = List.generate(120, (i) => 'print("第 $i 行")').join('\n');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 330,
            child: AskPreview(text: long, style: const TextStyle(fontSize: 14, height: 1.5)),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    final box = tester.getSize(find.byType(SingleChildScrollView));
    expect(box.height, lessThanOrEqualTo(260));
    expect(find.textContaining('第 119 行'), findsOneWidget);
    // 内容比框高 → 能真的滚到底把最后一行露出来
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -3000));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('短预览不撑高，也不多出空白', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: AskPreview(
            key: const Key('p'),
            text: '标题 · 便笺id',
            style: const TextStyle(fontSize: 14),
          ),
        ),
      ),
    ));
    final box = tester.getSize(find.byKey(const Key('p')));
    expect(box.height, lessThan(40));
  });
}
