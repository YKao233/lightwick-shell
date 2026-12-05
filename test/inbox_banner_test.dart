import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/agent_page.dart';
import 'package:lightwick_shell/agent/inbox_client.dart';
import 'package:lightwick_shell/theme.dart';

/// 假的收件箱：只回一条，记下谁被标了已读。
class _FakeInbox extends InboxClient {
  _FakeInbox() : super(baseUrl: 'https://example.invalid', token: '');

  final List<String> read = [];

  @override
  Future<List<InboxNudge>> fetch({String after = ''}) async {
    if (after == 'n1') return const [];
    return const [
      InboxNudge(id: 'n1', text: '今天「交电费」到期了，别忘了。', at: ''),
    ];
  }

  @override
  Future<bool> markRead(String id) async {
    read.add(id);
    return true;
  }

  @override
  void close() {}
}

void main() {
  final dir =
      '${Directory.current.path}${Platform.pathSeparator}build'
      '${Platform.pathSeparator}tmp_inbox_test';

  setUpAll(() {
    Directory(dir).createSync(recursive: true);
  });

  tearDownAll(() {
    try {
      Directory(dir).deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('前台取到巡检话就挂横幅，点开后落进对话并标已读', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.lightwick.handbook/paths'),
          (call) async {
            if (call.method == 'filesDir') return dir;
            return null;
          },
        );

    final fake = _FakeInbox();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: AgentPage(pollInbox: true, inbox: fake),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('小花想跟你说一句'), findsOneWidget);
    expect(find.text('今天「交电费」到期了，别忘了。'), findsOneWidget);

    await tester.tap(find.text('今天「交电费」到期了，别忘了。'));
    await tester.pumpAndSettle();

    // 横幅收掉，话留在对话里；服务端那条也标成读过了。
    expect(find.text('小花想跟你说一句'), findsNothing);
    expect(find.text('今天「交电费」到期了，别忘了。'), findsOneWidget);
    expect(fake.read, ['n1']);

    // 拆掉页面，让 90 秒轮询的定时器跟着取消，别留到测试结束。
    await tester.pumpWidget(const SizedBox());
  });
}
