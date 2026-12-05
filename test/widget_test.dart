import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/api.dart';

void main() {
  test('相对路径转网址，中文要逐段编码', () {
    final u = HandApi.urlFor('reports/便笺面板/便笺本.html');
    expect(u.startsWith(kBaseUrl), isTrue);
    expect(u.contains(RegExp(r'%E4%BE%BF')), isTrue);
    expect(u.contains(' '), isFalse);
  });

  test('列表解析：缺字段不炸', () {
    final item = HandItem.fromJson({'title': '', 'path': 'a/b.html', 'mtime': 1});
    expect(item.title, '未命名');
    expect(item.path, 'a/b.html');
  });
}
