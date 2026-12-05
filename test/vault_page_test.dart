import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/api.dart';
import 'package:lightwick_shell/theme.dart';
import 'package:lightwick_shell/vault_page.dart';

/// 收藏页这一版：默认列全部资料，筛选与搜索都落在同一份列表上，
/// 归档箱是独立的 scope，不是同一个列表的另一种排序。
Widget _app(Widget child) => MaterialApp(
  theme: buildTheme(Brightness.light),
  home: Scaffold(body: child),
);

VaultItem _it(
  String name, {
  String kind = 'doc',
  int size = 1024,
  String scope = 'main',
}) {
  final dot = name.lastIndexOf('.');
  return VaultItem(
    name: name,
    size: size,
    mtime: DateTime(2026, 11, 27, 13, 55).millisecondsSinceEpoch ~/ 1000,
    kind: kind,
    ext: dot < 0 ? '' : name.substring(dot + 1).toLowerCase(),
    tags: const [],
    scope: scope,
    path: '/tmp/$name',
  );
}

Future<List<VaultItem>> Function(String) _load() =>
    (scope) async => scope == 'archive'
    ? [_it('旧资料.mp4', kind: 'video', scope: 'archive')]
    : [
        _it('判断-摇晃香槟瓶内压力-20261127.md', kind: 'doc', size: 2684),
        _it(
          'Screenrecorder-2026-11-30-23-16-04-332.mp4',
          kind: 'video',
          size: 7864320,
        ),
        _it('1795925571091.jpg', kind: 'image', size: 345088),
      ];

Widget _page({Future<List<VaultItem>> Function(String)? load}) => _app(
  VaultPage(
    load: load ?? _load(),
    thumb: (_) => MemoryImage(Uint8List.fromList(const [0])),
  ),
);

void main() {
  testWidgets('默认列全部，筛选「视频」只剩视频', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    expect(find.text('3 个资料'), findsOneWidget);
    expect(find.text('判断-摇晃香槟瓶内压力-20261127.md'), findsOneWidget);

    await tester.tap(find.text('视频'));
    await tester.pumpAndSettle();

    expect(find.text('判断-摇晃香槟瓶内压力-20261127.md'), findsNothing);
    expect(find.text('1 个资料'), findsOneWidget);
  });

  testWidgets('搜索按文件名过滤，没命中给空提示', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '香槟');
    await tester.pumpAndSettle();
    expect(find.text('判断-摇晃香槟瓶内压力-20261127.md'), findsOneWidget);
    expect(find.text('1 个资料'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '不存在的名字');
    await tester.pumpAndSettle();
    expect(find.text('没找到「不存在的名字」'), findsOneWidget);
  });

  testWidgets('切到归档箱只读归档 scope', (tester) async {
    await tester.pumpWidget(_page());
    await tester.pumpAndSettle();

    await tester.tap(find.text('归档箱'));
    await tester.pumpAndSettle();

    expect(find.text('旧资料.mp4'), findsOneWidget);
    expect(find.text('判断-摇晃香槟瓶内压力-20261127.md'), findsNothing);
  });

  testWidgets('空收藏给空态文案', (tester) async {
    await tester.pumpWidget(_page(load: (_) async => []));
    await tester.pumpAndSettle();

    expect(find.text('这里还空着，点右上角「加入」。'), findsOneWidget);
  });
}
