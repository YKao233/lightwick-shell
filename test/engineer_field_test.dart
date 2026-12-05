import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/engineer/client.dart';
import 'package:lightwick_shell/engineer/field.dart';

typedef Json = Map<String, dynamic>;

const _route = '/api/engineer/reports';

Json _report(String id, String title, String text, {Json extra = const {}}) => {
  'id': id,
  'title': title,
  'mode': 'field',
  'date': '2026-12-05',
  'equipment': '量测台',
  'entries': [
    {'id': '$id-entry', 'kind': '现场事实', 'text': text, 'images': <String>[]},
  ],
  ...extra,
};

class _Conflict extends Fake implements EngineerApiException {
  @override
  int get status => 409;

  @override
  String get message => '版本冲突';
}

class _Client extends Fake implements EngineerClient {
  _Client([List<Json>? seed]) : reports = [...?seed];

  final List<Json> reports;
  final writes = <Json>[];
  int revision = 6;
  bool conflict = false;

  @override
  Map<String, String> get headers => const {'Cookie': 'session=fake'};

  @override
  Uri url(String path) => Uri.parse('https://example.test$path');

  @override
  Future<Json> get(String path) async {
    expect(path, _route);
    return {'revision': revision, 'reports': reports.toList()};
  }

  @override
  Future<Json> post(String path, Json body) async {
    expect(path, _route);
    writes.add(body);
    if (conflict || body['revision'] != revision) throw _Conflict();
    final draft = body['report'] as Json;
    final index = reports.indexWhere((r) => r['id'] == draft['id']);
    final updated = <String, dynamic>{
      if (index >= 0) ...reports[index],
      'id': draft['id'] ?? 'new',
      ...draft,
    };
    switch (draft['reportAction']) {
      case 'archive':
        updated['archivedAt'] = '2026-12-05';
      case 'unarchive':
        updated['archivedAt'] = null;
      case 'trash':
        updated['deletedAt'] = '2026-12-05';
      case 'restore':
        updated['deletedAt'] = null;
        updated['archivedAt'] = null;
    }
    if (draft['newEntry'] case final Json entry) {
      updated['entries'] = [
        {'id': 'new-entry', 'images': <String>[], ...entry},
      ];
    }
    if (draft['entryChange'] case final Json change) {
      updated['entries'] = [
        for (final entry in (updated['entries'] as List).cast<Json>())
          if (entry['id'] == change['id']) {...entry, ...change} else entry,
      ];
    }
    if (index < 0) {
      reports.add(updated);
    } else {
      reports[index] = updated;
    }
    return {'revision': ++revision, 'report': updated};
  }
}

Future<void> _open(
  WidgetTester tester,
  _Client client, {
  VoidCallback? old,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 640);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: EngineerFieldPage(client: client, openLegacy: old ?? () {}),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder _input(String label) => find.widgetWithText(TextField, label);

void main() {
  testWidgets('320dp 列表按正文搜索并保留回退入口', (tester) async {
    final client = _Client([
      _report('active', '当班现场', '间隙异常'),
      _report('archive', '归档记录', '间隙正常', extra: {'archivedAt': '2026-12-04'}),
    ]);
    var opened = false;
    await _open(tester, client, old: () => opened = true);
    expect(find.text('当班现场'), findsOneWidget);
    expect(find.text('归档记录'), findsNothing);
    expect(
      tester.getSize(find.widgetWithText(FilledButton, '新建记录')).height,
      greaterThanOrEqualTo(44),
    );
    await tester.enterText(_input('搜索标题或正文'), '正常');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的记录，试试换个关键词。'), findsOneWidget);
    await _tap(tester, '已归档');
    expect(find.text('归档记录'), findsOneWidget);
    await _tap(tester, '旧版网页');
    expect(opened, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('新建保存长文和原始 revision', (tester) async {
    final client = _Client();
    await _open(tester, client);
    await _tap(tester, '新建记录');
    await tester.enterText(_input('标题'), '交班记录');
    final long = List.filled(120, '温度保持 23 ℃\n压差仍需复测。').join('\n');
    await tester.enterText(_input('正文'), long);
    await tester.pumpAndSettle();
    await _tap(tester, '保存记录');
    final saved = client.writes.single;
    expect(saved['revision'], 6);
    expect(saved['report']['mode'], 'field');
    expect(saved['report']['newEntry']['text'], long);
    expect(find.text('交班记录'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('409 不覆盖，不清空草稿，也不以新版本重试', (tester) async {
    final client = _Client([_report('one', '测量记录', '原始资料')])..conflict = true;
    await _open(tester, client);
    await _tap(tester, '测量记录');
    await _tap(tester, '编辑记录');
    await tester.enterText(_input('正文'), '尚未同步');
    await _tap(tester, '保存记录');
    expect(client.writes.single['revision'], 6);
    final body = tester.widget<TextField>(_input('正文'));
    expect(body.controller?.text, '尚未同步');
    final save = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '保存记录'),
    );
    expect(save.onPressed, isNull);
    expect(find.text('别处更新了档案，本次没有写入。当前草稿仍保留。'), findsOneWidget);
  });

  testWidgets('兼容无编号图片标记，移除旧图时重排剩余编号', (tester) async {
    const first = '11111111111111111111111111111111.jpg';
    const second = '22222222222222222222222222222222.jpg';
    final client = _Client([
      _report(
        'one',
        '配图记录',
        '',
        extra: {
          'entries': [
            {
              'id': 'one-entry',
              'kind': '现场事实',
              'text': '测量前\u2063测量后\u2063\uE001结果',
              'images': [first, second],
            },
          ],
          'attachments': [
            {'file': first, 'label': '量尺'},
            {'file': second, 'label': '显微镜'},
          ],
        },
      ),
    ]);
    await _open(tester, client);
    await _tap(tester, '配图记录');
    expect(find.text('图 1 · 量尺'), findsOneWidget);
    await _tap(tester, '编辑记录');
    expect(
      tester.widget<TextField>(_input('正文 · 第 1 段')).controller?.text,
      '测量前',
    );
    await tester.scrollUntilVisible(
      find.text('移除图 1'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await _tap(tester, '移除图 1');
    await _tap(tester, '保存记录');
    final change = client.writes.single['report']['entryChange'] as Json;
    expect(change['id'], 'one-entry');
    expect(change['images'], [second]);
    expect(change['imageLabels'], {second: '显微镜'});
    expect(change['text'], '测量前测量后\u2063\uE000结果');
    expect(client.writes.single['report'], isNot(contains('newAttachments')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('归档、移入回收站、恢复时不提交正文或新附件', (tester) async {
    final client = _Client([_report('one', '巡检记录', '设备运行正常')]);
    await _open(tester, client);
    await _tap(tester, '巡检记录');
    await _tap(tester, '归档');
    expect(find.text('巡检记录'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, '已归档'));
    await tester.pumpAndSettle();
    await _tap(tester, '巡检记录');
    await _tap(tester, '移入回收站');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('移入回收站'),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, '回收站');
    await _tap(tester, '巡检记录');
    await _tap(tester, '恢复到现场');
    await _tap(tester, '现场');
    expect(find.text('巡检记录'), findsOneWidget);
    expect(client.writes.map((w) => w['revision']), [6, 7, 8]);
    final bodies = client.writes.map((w) => w['report'] as Json);
    expect(bodies.map((r) => r['reportAction']), [
      'archive',
      'trash',
      'restore',
    ]);
    for (final body in bodies) {
      expect(body['equipment'], '量测台');
      expect(body.keys, isNot(contains('entryChange')));
      expect(body.keys, isNot(contains('newAttachments')));
    }
  });
}
