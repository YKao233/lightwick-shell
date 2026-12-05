import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/note_md.dart';

/// 用她那条真便笺的正文跑一遍渲染：
/// 只要某个块的渲染器没配好，库里会印一行英文「placeholder」顶上，
/// 所以断言就是——树上不能有 placeholder，且列表里的字要看得见。
void main() {
  const body = '测试图片显示\n\n'
      '![图片](/api/note/image/33d87366f518451aadbfce297ad41516.jpg)\n\n'
      '图片后面的一句话，用来确认图片块没把后面的文字吞掉。\n\n\n'
      '- 三全水饺\n';

  Map<String, BlockComponentBuilder> builders() => {
        ...standardBlockComponentBuilderMap,
        ParagraphBlockKeys.type: ParagraphBlockComponentBuilder(
          configuration: standardBlockComponentConfiguration.copyWith(
            placeholderText: (_) => '把今天的小事写下来…',
          ),
        ),
        ImageBlockKeys.type: ImageBlockComponentBuilder(),
      };

  testWidgets('真便笺渲染：没有 placeholder，列表文字看得见', (tester) async {
    final md = body.replaceAll(
        '](/api/note/', '](http://100.116.22.25:8765/api/note/');
    final state = EditorState(document: NoteMd.parse(md));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 390,
          height: 800,
          child: AppFlowyEditor(
            editorState: state,
            blockComponentBuilders: builders(),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 300));

    final texts = find.byType(RichText).evaluate().map((e) {
      return (e.widget as RichText).text.toPlainText();
    }).toList();
    // ignore: avoid_print
    print('可见文本: $texts');

    expect(texts.any((t) => t.contains('placeholder')), isFalse,
        reason: '还有块掉进了兜底渲染');
    expect(texts.any((t) => t.contains('三全水饺')), isTrue,
        reason: '列表项的文字没渲染出来');
    expect(texts.any((t) => t.contains('测试图片显示')), isTrue);
    expect(texts.any((t) => t.contains('图片后面的一句话')), isTrue);
  });
}
