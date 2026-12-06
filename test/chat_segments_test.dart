import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/chat_segments.dart';

void main() {
  test('一段话还是一段', () {
    expect(chatSegments('就这样，没别的。'), ['就这样，没别的。']);
  });

  test('空行切成两条', () {
    expect(chatSegments('第一句。\n\n第二句。'), ['第一句。', '第二句。']);
  });

  test('单换行不切', () {
    expect(chatSegments('第一句。\n第二句。'), ['第一句。\n第二句。']);
  });

  test('代码块里的空行不算分段', () {
    const code = '看这个：\n```dart\nvoid main() {\n\n}\n```\n就这样。';
    expect(chatSegments(code).length, 1);
  });

  test('孤零零的标点并回去', () {
    expect(chatSegments('好。\n\n。'), ['好。\n。']);
  });

  test('空串给空表', () {
    expect(chatSegments('   \n\n '), isEmpty);
  });
}
