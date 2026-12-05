// 她说「这张图」的时候，图要跟着句子一起存、一起回放。
import 'dart:io';

import 'package:dart_agent_core/dart_agent_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/agent_page.dart';
import 'package:lightwick_shell/agent/sessions.dart';

/// 1×1 的透明 PNG，够小了。
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAE'
    'hQGAhKmMIQAAAABJRU5ErkJggg==';

void main() {
  test('带图的消息存进本机，读回来图还在', () async {
    final box = '${Directory.current.path}${Platform.pathSeparator}build'
        '${Platform.pathSeparator}tmp_image_msg';
    Directory(box).createSync(recursive: true);
    addTearDown(() {
      try {
        Directory(box).deleteSync(recursive: true);
      } catch (_) {}
    });

    final state = AgentState(sessionId: 'shot');
    state.history.messages.add(
      UserMessage([
        TextPart('这张当路书封面，行不行？'),
        ImagePart(_png, 'image/png'),
      ]),
    );
    state.history.messages.add(
      ModelMessage(model: 'test', textOutput: '行，天占了大半。'),
    );
    await FileStateStorage(box).save(state);

    final back = await FileStateStorage(box).loadOrCreate('shot', null);
    final first = back.history.messages.first as UserMessage;
    expect(
      first.contents.whereType<TextPart>().map((p) => p.text).join(),
      '这张当路书封面，行不行？',
    );
    final shot = first.contents.whereType<ImagePart>().single;
    expect(shot.base64Data, _png);
    expect(shot.mimeType, 'image/png');
  });

  testWidgets('回放带图的话，气泡里有图', (tester) async {
    final fixture = '${Directory.current.path}${Platform.pathSeparator}build'
        '${Platform.pathSeparator}tmp_image_page';
    Directory(fixture).createSync(recursive: true);
    addTearDown(() {
      try {
        Directory(fixture).deleteSync(recursive: true);
      } catch (_) {}
    });
    const id = 'image-chat';

    await tester.runAsync(() async {
      final store = SessionStore('$fixture/agent');
      final state = AgentState(sessionId: id);
      state.history.messages.add(
        UserMessage([
          TextPart('这张当路书封面，行不行？'),
          ImagePart(_png, 'image/png'),
        ]),
      );
      state.history.messages.add(
        ModelMessage(model: 'test', textOutput: '行，天占了大半。'),
      );
      await FileStateStorage('$fixture/agent').save(state);
      store.save([
        ChatSession(id: id, title: '照片', updated: 1, profile: 'work'),
      ], current: id);
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.lightwick.handbook/paths'),
          (_) async => fixture,
        );

    await tester.pumpWidget(const MaterialApp(home: AgentPage()));
    final photo = find.byWidgetPredicate(
      (w) => w is Image && w.image is MemoryImage,
    );
    for (var attempt = 0; attempt < 16 && photo.evaluate().isEmpty; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    }
    expect(photo, findsOneWidget);
    expect(find.textContaining('这张当路书封面'), findsOneWidget);
  });
}
