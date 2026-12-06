
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/agent_material.dart';
import 'package:lightwick_shell/agent/hand_process_fold.dart';
import 'package:lightwick_shell/theme.dart';

Widget _host({required bool busy, List<ProcessStep>? steps}) {
  const t = Tokens.light;
  const s = ConduitSkin.light;
  return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Color(0xFFF6EDE7),
        body: Center(
          child: Container(
            width: 390,
            padding: const EdgeInsets.all(16),
            color: Color(0xFFF6EDE7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('小花', style: serifStyle(t, size: 13.5, color: s.ink)),
                const SizedBox(height: 4),
                HandProcessFold(
                  steps: steps ??
                      [
                        ProcessStep('翻了九条便笺')
                          ..done = true,
                        ProcessStep('看了周报草稿')
                          ..done = true,
                      ],
                  busy: busy,
                  skin: s,
                  tokens: t,
                ),
              ],
            ),
          ),
        ),
      ),
  );
}

void main() {
  testWidgets('过程默认收起，点开才一条条列出来', (tester) async {
    await tester.pumpWidget(_host(busy: false));
    await tester.pumpAndSettle();

    expect(find.text('看过 2 步'), findsOneWidget);
    expect(find.text('翻了九条便笺'), findsNothing);

    await tester.tap(find.text('看过 2 步'));
    await tester.pumpAndSettle();

    expect(find.text('翻了九条便笺'), findsOneWidget);
    expect(find.text('看了周报草稿'), findsOneWidget);
  });

  testWidgets('还在跑的时候展开，显示最后一步', (tester) async {
    await tester.pumpWidget(_host(busy: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('看了周报草稿'), findsWidgets);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
  });

}
