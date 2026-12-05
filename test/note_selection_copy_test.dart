import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/note_editor_page.dart';
import 'package:lightwick_shell/theme.dart';

/// 便笺正文是 appflowy 编辑器：手机上它只画选中手柄和放大镜，不带系统那排
/// 「复制」。这条测试盯的就是补上去的浮条——有选区时能看见「复制」，
/// 点一下真的写进剪贴板。
void main() {
  testWidgets('便笺选中文字 → 浮条出现 → 点复制进剪贴板', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map;
          copied.add('${args['text']}');
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const NoteEditorPage(
          title: '测试便笺',
          body: '今天去了河边，风很大。\n\n回来的时候买了两斤橘子。',
          date: '2026-11-30',
          time: '20:15',
        ),
      ),
    );
    await tester.pumpAndSettle();

    final editor = tester.widget<AppFlowyEditor>(find.byType(AppFlowyEditor));
    final state = editor.editorState;
    // 长按选词最终落到的就是这一步：uiEvent 驱动的非折叠选区。
    state.updateSelectionWithReason(
      Selection(
        start: Position(path: [0], offset: 0),
        end: Position(path: [0], offset: 4),
      ),
      reason: SelectionUpdateReason.uiEvent,
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('复制'), findsOneWidget, reason: '选中后没浮出复制条');
    expect(find.text('剪切'), findsOneWidget);
    expect(find.text('粘贴'), findsOneWidget);
    expect(find.text('全选'), findsOneWidget);

    final bar = tester.getRect(find.text('复制'));
    expect(bar.left, greaterThanOrEqualTo(0));
    expect(bar.top, greaterThanOrEqualTo(0));

    await tester.tap(find.text('复制'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(copied, isNotEmpty, reason: '点了复制，剪贴板没收到东西');
    expect(copied.last, '今天去了');
  });
}
