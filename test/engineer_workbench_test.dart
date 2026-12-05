import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/engineer/client.dart';
import 'package:lightwick_shell/engineer/workbench.dart';
import 'package:lightwick_shell/theme.dart';

class _Client extends Fake implements EngineerClient {
  static const _field = {
    'id': 'one',
    'date': '2026-12-05',
    'mode': 'field',
    'title': '夜班曝光现场',
    'equipment': '清洁后复测',
    'entries': [
      {'id': 'sub', 'text': '空板经过曝光后检查边缘，先补三组对照。'},
    ],
  };
  static const _note = {
    'id': 'two',
    'title': '曝光量与缺边',
    'updatedAt': '2026-12-05',
    'status': '待确认',
    'understanding': '不同批次不能直接套用同一个判据。',
  };
  bool available = true;

  @override
  Future<Map<String, dynamic>> get(String path) async {
    if (!available) throw const EngineerApiException(503, '服务暂不可用');
    if (path.endsWith('/reports'))
      return {
        'revision': 1,
        'reports': [
          _field,
          {
            ..._field,
            'id': 'archived',
            'title': '不在最近记录',
            'archivedAt': '2026-12-05',
          },
        ],
      };
    if (path.endsWith('/learning'))
      return {
        'revision': 1,
        'notes': [_note],
      };
    if (path.endsWith('/questions'))
      return {
        'revision': 1,
        'questions': [
          {'id': 'q', 'title': '何时做复测', 'status': '待验证', 'verify': '隔班再量'},
        ],
      };
    if (path.endsWith('/process'))
      return {
        'revision': 1,
        'cases': <Object>[],
        'baseline': {'values': <String, dynamic>{}},
        'schema': {
          'caseFields': [
            {'key': 'phenomenon', 'label': '现象'},
          ],
          'statuses': ['进行中', '待验证', '已验证', '已关闭'],
          'baseline': [
            {
              'key': 's',
              'title': '曝光',
              'fields': [
                {'key': 'dose', 'label': '曝光量'},
              ],
            },
          ],
        },
      };
    if (path.endsWith('/cards'))
      return {
        'items': [
          {
            'title': '黏度测量',
            'file': '黏度测量.html',
            'category': '测量方法',
            'summary': '先对齐参数与量程',
          },
          {'title': '放板口径', 'file': '放板.html', 'category': '作业卡'},
        ],
      };
    if (path.endsWith('/index.json'))
      return {
        'items': [
          {
            'title': '摇晃会升高香槟瓶内压力吗',
            'file': '判断.html',
            'type': '材料判断',
            'date': '2026-11-27',
            'venue': 'J. Colloid Interface Sci. 439 (2015) 42–53',
          },
        ],
      };
    throw StateError(path);
  }

  @override
  Future<String> getDocument(String path) async =>
      '<main><h1>黏度测量</h1><h2>仪器与量程</h2><p>先核对适用范围。</p><table><tr><th>测点</th><th>量程</th></tr><tr><td>样件</td><td>5–10</td></tr></table></main>';

  @override
  Uri url(String path) => Uri.parse('https://localhost$path');

  @override
  Map<String, String> get headers => const {};
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.pageBack();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('does not send archive context until explicit confirmation', (
    tester,
  ) async {
    final client = _Client();
    String? sent;
    await tester.pumpWidget(
      MaterialApp(
        home: EngineerWorkbench(
          client: client,
          openOriginal: (_, _) {},
          sendPrompt: (_, p) => sent = p,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, find.byTooltip('交给小花'));
    await _tap(tester, find.text('考我'));
    expect(sent, isNull);
    await _tap(tester, find.text('发送给小花'));
    expect(sent, contains('不同批次不能直接套用同一个判据'));
  });

  testWidgets('assistant entry stays icon-only with a 48dp target', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EngineerWorkbench(
          client: _Client(),
          openOriginal: (_, _) {},
          sendPrompt: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('交给小花'), findsNothing);
    final tip = find.byTooltip('交给小花');
    expect(tip, findsOneWidget);
    final button = find.descendant(
      of: tip,
      matching: find.byType(FilledButton),
    );
    final size = tester.getSize(button);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    expect(find.byIcon(Icons.auto_awesome_outlined), findsOneWidget);
  });

  testWidgets('narrow screen and large text keep hero readable', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final scale in const [1.3, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: EngineerWorkbench(
            client: _Client(),
            openOriginal: (_, _) {},
            sendPrompt: (_, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'scale $scale');
      expect(find.byTooltip('交给小花'), findsOneWidget);
      expect(
        tester.getSize(find.byType(FilledButton).first).width,
        greaterThanOrEqualTo(48),
      );
      expect(
        find.byWidgetPredicate((w) {
          if (w is! Image) return false;
          final image = w.image;
          return image is AssetImage &&
              image.assetName.contains('engineer-hana-hero');
        }),
        scale > 1.25 ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets('unavailable feed still opens sections and offers refresh', (
    tester,
  ) async {
    final client = _Client()..available = false;
    await tester.pumpWidget(
      MaterialApp(
        home: EngineerWorkbench(
          client: client,
          openOriginal: (_, _) {},
          sendPrompt: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final hint = find.textContaining('有档案暂时未读到');
    await tester.scrollUntilVisible(hint, 260);
    expect(hint, findsOneWidget);
    client.available = true;
    final refresh = find.byWidgetPredicate(
      (w) => w is IconButton && w.tooltip == '刷新最近记录',
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -360));
    await tester.pumpAndSettle();
    await _tap(tester, refresh);
    expect(hint, findsNothing);
    final recent = find.text('夜班曝光现场');
    await tester.scrollUntilVisible(recent, 180);
    await _tap(tester, recent);
    expect(find.text('夜班曝光现场'), findsWidgets);
    expect(find.text('编辑记录'), findsOneWidget);
    expect(find.text('不在最近记录'), findsNothing);
  });

  final capture = Platform.environment['ENGINEER_CAPTURE_DIR'];
  final cjkFont = Platform.environment['ENGINEER_CAPTURE_FONT'];
  final iconsFont = Platform.environment['ENGINEER_CAPTURE_ICONS'];
  for (final size in const [Size(360, 800), Size(390, 844)]) {
    for (final brightness in Brightness.values) {
      testWidgets('native screens ${size.width.toInt()} ${brightness.name}', (
        tester,
      ) async {
        if (capture != null) {
          for (final entry in {
            'Noto Sans CJK SC': cjkFont!,
            'MaterialIcons': iconsFont!,
          }.entries) {
            final loader = FontLoader(entry.key)
              ..addFont(
                Future.value(
                  ByteData.sublistView(File(entry.value).readAsBytesSync()),
                ),
              );
            await loader.load();
          }
        }
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final key = GlobalKey();
        final theme = buildTheme(brightness);
        final fontTheme = capture == null
            ? theme
            : theme.copyWith(
                textTheme: theme.textTheme.apply(
                  fontFamily: 'Noto Sans CJK SC',
                ),
              );
        Future<void> shot(String name) async {
          expect(tester.takeException(), isNull, reason: name);
          if (capture == null) return;
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            File('$capture/${size.width.toInt()}-${brightness.name}-$name.png')
                .writeAsBytesSync(bytes!.buffer.asUint8List());
            image.dispose();
          });
          expect(tester.takeException(), isNull, reason: 'capture $name');
        }

        final client = _Client();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: fontTheme,
              initialRoute: '/engineer',
              home: const SizedBox.shrink(),
              routes: {
                '/engineer': (_) => EngineerWorkbench(
                  client: client,
                  openOriginal: (_, _) {},
                  sendPrompt: (_, _) {},
                ),
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final label in ['现场记录', '学习笔记', '疑问簿', '材料判断', '制程分析', '卡片库']) {
          final tile = find
              .ancestor(
                of: find.text(label).first,
                matching: find.byType(InkWell),
              )
              .first;
          final hit = tester.getSize(tile);
          expect(hit.width, greaterThanOrEqualTo(44));
          expect(hit.height, greaterThanOrEqualTo(44));
        }
        await shot('workbench');
        for (final (label, name) in [
          ('现场记录', 'field'),
          ('疑问簿', 'questions'),
          ('学习笔记', 'learning'),
          ('制程分析', 'process'),
          ('材料判断', 'material'),
          ('卡片库', 'cards'),
        ]) {
          final target = find.text(label).first;
          await _tap(tester, target);
          for (final chip in find.byType(ChoiceChip).evaluate()) {
            final hit = tester.getSize(find.byWidget(chip.widget));
            expect(hit.width, greaterThanOrEqualTo(44), reason: name);
            expect(hit.height, greaterThanOrEqualTo(44), reason: name);
          }
          for (final action in find.byType(IconButton).evaluate()) {
            final hit = tester.getSize(find.byWidget(action.widget));
            expect(hit.width, greaterThanOrEqualTo(44), reason: name);
            expect(hit.height, greaterThanOrEqualTo(44), reason: name);
          }
          await shot(name);
          if (name == 'cards') {
            await _tap(tester, find.text('黏度测量'));
            await shot('document');
            await _back(tester);
          }
          await _back(tester);
        }
      });
    }
  }
}
