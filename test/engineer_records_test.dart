import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/engineer/client.dart';
import 'package:lightwick_shell/engineer/records.dart';
import 'package:lightwick_shell/theme.dart';

const learningPath = '/api/engineer/learning';
const processPath = '/api/engineer/process';
const questionsPath = '/api/engineer/questions';
const reportId = '11111111111111111111111111111111';
const entryId = '22222222222222222222222222222222';
typedef Json = Map<String, dynamic>;

class _Conflict implements EngineerApiException {
  @override
  int get status => 409;
  @override
  String get message => '版本冲突';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Client implements EngineerClient {
  final data = <String, Json>{
    '/api/engineer/reports': {
      'reports': [
        {'id': reportId, 'title': '夜班曝光现场'},
      ],
    },
    learningPath: {'revision': 1, 'notes': <Json>[]},
    questionsPath: {'revision': 1, 'questions': <Json>[]},
    processPath: {
      'revision': 1,
      'cases': <Json>[],
      'baseline': {'values': <String, dynamic>{}},
      'schema': {
        'baseline': [
          {
            'key': 'exposure',
            'title': '曝光',
            'note': '统一判据',
            'fields': [
              {'key': 'energy', 'label': '曝光量'},
            ],
          },
        ],
        'caseFields': [
          {'key': 'phenomenon', 'label': '现象与判据'},
        ],
      },
    },
  };
  final writes = <Json>[];
  late Future<Json> Function(String, Json) onPost;

  @override
  Future<Json> get(String path) async => data[path]!;

  @override
  Future<Json> post(String path, Json body) async {
    writes.add(body);
    return onPost(path, body);
  }

  @override
  Uri url(String path) => Uri.parse('http://localhost$path');
  @override
  Map<String, String> get headers => {};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _render(
  WidgetTester tester,
  Widget screen, {
  Brightness brightness = Brightness.light,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 800);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(theme: buildTheme(brightness), home: screen),
  );
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);
Finder get _save => find.widgetWithText(TextButton, '保存');

void main() {
  testWidgets(
    'learning list search, filtered state and conflict merge keep user input',
    (tester) async {
      final client = _Client();
      final note = {
        'id': entryId,
        'title': '曝光剂量',
        'status': '待确认',
        'understanding': '初稿',
      };
      client.data[learningPath] = {
        'revision': 1,
        'notes': [
          note,
          {'id': reportId, 'title': '防焊材料', 'status': '待确认'},
        ],
      };
      client.onPost = (_, body) async {
        if (body['revision'] == 1) {
          client.data[learningPath] = {
            'revision': 2,
            'notes': [
              {...note, 'topic': '新版分类'},
            ],
          };
          throw _Conflict();
        }
        final saved = {...note, ...body['note'] as Json};
        client.data[learningPath] = {
          'revision': 3,
          'notes': [saved],
        };
        return {'revision': 3, 'note': saved};
      };
      await _render(
        tester,
        EngineerLearningPage(client: client, openLegacy: () {}),
      );
      await tester.tap(find.text('待确认 2'));
      await tester.enterText(_field('搜索笔记'), '剂量');
      await tester.pumpAndSettle();
      expect(find.text('防焊材料'), findsNothing);
      await tester.tap(find.text('曝光剂量'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      final understanding = _field('我的理解');
      await tester.ensureVisible(understanding);
      await tester.enterText(understanding, '我的草稿不能丢');
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(understanding).controller!.text,
        '我的草稿不能丢',
      );
      expect(tester.widget<TextButton>(_save).onPressed, isNull);
      await tester.tap(find.text('核对最新版本'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(_field('工序 / 分类')).controller!.text,
        '新版分类',
      );
      expect(
        tester.widget<TextField>(understanding).controller!.text,
        '我的草稿不能丢',
      );
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(client.writes.last['revision'], 2);
      expect((client.writes.last['note'] as Json)['understanding'], '我的草稿不能丢');
      expect(find.text('已保存。'), findsOneWidget);
      expect(find.text('删除笔记'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'process baseline follows server keys and case delete requires confirmation',
    (tester) async {
      final client = _Client();
      client.data[processPath]!['cases'] = [
        {
          'id': entryId,
          'title': '某批号曝光异常',
          'status': '进行中',
          'phenomenon': '显影后缺口',
        },
      ];
      client.onPost = (_, body) async {
        if (body['action'] == 'baseline') {
          final baseline = {'values': body['values']};
          client.data[processPath]!.addAll({
            'revision': 2,
            'baseline': baseline,
          });
          return {'revision': 2, 'baseline': baseline};
        }
        client.data[processPath]!.addAll({'revision': 3, 'cases': <Json>[]});
        return {'revision': 3, 'deleted': entryId};
      };
      await _render(
        tester,
        EngineerProcessPage(client: client, openLegacy: () {}),
        brightness: Brightness.dark,
      );
      await tester.tap(find.text('制程基线'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('曝光量'), '120 mJ/cm²');
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(client.writes.single, {
        'revision': 1,
        'action': 'baseline',
        'values': {
          'exposure': {'energy': '120 mJ/cm²'},
        },
      });
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('某批号曝光异常'));
      await tester.pumpAndSettle();
      final remove = find.text('删除案例');
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(client.writes, hasLength(1));
      await tester.tap(find.text('确认删除'));
      await tester.pumpAndSettle();
      expect(client.writes.last, {
        'revision': 2,
        'action': 'delete-case',
        'caseId': entryId,
      });
      expect(find.text('某批号曝光异常'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('question requires title, can select source and opens legacy', (
    tester,
  ) async {
    final client = _Client();
    var legacy = false;
    client.onPost = (_, body) async => {
      'revision': 2,
      'question': {...body['question'] as Json, 'id': entryId},
    };
    await _render(
      tester,
      EngineerQuestionsPage(client: client, openLegacy: () => legacy = true),
    );
    await tester.tap(find.byTooltip('打开旧网页版'));
    expect(legacy, isTrue);
    expect(
      tester.getSize(find.byTooltip('打开旧网页版')).height,
      greaterThanOrEqualTo(44),
    );
    await tester.tap(find.text('新建疑问'));
    await tester.pumpAndSettle();
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(find.text('请填写疑问标题。'), findsOneWidget);
    expect(client.writes, isEmpty);
    await tester.enterText(_field('疑问标题'), '如何识别曝光偏差？');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final source = find.text('选择来源');
    await tester.scrollUntilVisible(
      source,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(source);
    await tester.pumpAndSettle();
    await tester.tap(source);
    await tester.pumpAndSettle();
    await tester.tap(find.text('夜班曝光现场'));
    await tester.pumpAndSettle();
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect((client.writes.single['question'] as Json)['source'], {
      'kind': 'report',
      'id': reportId,
    });
    expect(find.text('已保存。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
