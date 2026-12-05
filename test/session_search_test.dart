import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/sessions.dart';

void main() {
  late Directory dir;
  late SessionStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sess-search');
    store = SessionStore(dir.path);
    File('${dir.path}/sessions.json').writeAsStringSync(jsonEncode({
      'version': 1,
      'current': 'a',
      'list': [
        {'id': 'a', 'title': '周报复盘', 'updated': 2, 'profile': 'work', 'count': 3},
        {'id': 'b', 'title': '云南路书', 'updated': 1, 'profile': 'work', 'count': 2},
      ],
    }));
    // a 的正文里没提住宿；b 提了。
    File('${dir.path}/a.json').writeAsStringSync('{"history":{"messages":[]}}');
    File('${dir.path}/b.json')
        .writeAsStringSync('{"t":"路书还差两晚住宿没定"}');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('按标题找得到', () {
    final hit = store.search(store.load(), '周报');
    expect(hit.map((s) => s.id), ['a']);
  });

  test('标题里没有、正文里有，也找得到', () {
    final hit = store.search(store.load(), '住宿');
    expect(hit.map((s) => s.id), ['b']);
  });

  test('空搜索还给全部', () {
    expect(store.search(store.load(), '  ').length, 2);
  });

  test('谁都没提过就是空', () {
    expect(store.search(store.load(), '银杏'), isEmpty);
  });
}
