import 'dart:convert';

import 'package:dart_agent_core/dart_agent_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lightwick_shell/agent/history_fit.dart';
import 'package:lightwick_shell/agent/memory_client.dart';

/// 记忆这部分不联机也能测：历史折叠是纯函数，客户端拿假 http。
void main() {
  AgentState stateWith(int turns) {
    final state = AgentState(sessionId: 'test');
    for (var i = 0; i < turns; i++) {
      state.history.messages.add(UserMessage.text('第 $i 轮：她今天在忙装修'));
      state.history.messages.add(ModelMessage(model: 'gpt-5.6-sol', textOutput: '第 $i 轮的回答'));
    }
    return state;
  }

  test('消息没超上限就一条不动', () {
    final state = stateWith(5);
    final digest = fitHistory(state);
    expect(state.history.messages.length, 10);
    expect(digest, isEmpty);
  });

  test('超上限时折掉早先的，尾巴留在原位', () {
    final state = stateWith(40); // 80 条，正好踩在服务端上限上
    final digest = fitHistory(state, maxMessages: 46, keepMessages: 16);
    expect(state.history.messages.length, lessThanOrEqualTo(46));
    expect(state.history.messages.first, isA<UserMessage>(),
        reason: '切点必须落在她的话上，不能把工具调用拆开');
    expect(digest, contains('她说过：'));
    expect(digest, contains('第 0 轮'));
    expect(state.metadata['digest'], digest, reason: '要点要随着 state 一起存下来');
  });

  test('再折一次会把新要点接在旧要点后面，并防止无限变长', () {
    final state = stateWith(40);
    fitHistory(state, maxMessages: 46, keepMessages: 16);
    for (var i = 0; i < 40; i++) {
      state.history.messages.add(UserMessage.text('又聊了 $i 条：她在挑窗帘'));
      state.history.messages.add(ModelMessage(model: 'gpt-5.6-sol', textOutput: '记下了'));
    }
    final digest = fitHistory(state, maxMessages: 46, keepMessages: 16);
    expect(digest.length, lessThanOrEqualTo(1700));
    expect(digest, contains('窗帘'));
  });

  test('recall 读得到 facts，挂了就返回空', () async {
    final base = Uri.parse('http://example.test/');
    var seen = '';
    final ok = MemoryClient(
      baseUrl: base.toString(),
      token: 'k',
      client: MockClient((req) async {
        seen = req.url.query;
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'ok': true,
            'facts': [
              {'text': '她怕冷，空调开到 26 度'},
              {'text': '  '},
            ],
          })),
          200,
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final facts = await ok.recall('空调');
    expect(facts, ['她怕冷，空调开到 26 度']);
    expect(seen, contains('q='));

    final bad = MemoryClient(
      baseUrl: base.toString(),
      token: '',
      client: MockClient((req) async => http.Response('no', 500)),
    );
    expect(await bad.recall('空调'), isEmpty);

    final down = MemoryClient(
      baseUrl: base.toString(),
      token: '',
      client: MockClient((req) async => throw Exception('offline')),
    );
    expect(await down.recall('空调'), isEmpty);
  });

  test('reportTurn 不把失败抛出去', () async {
    final client = MemoryClient(
      baseUrl: 'http://example.test/',
      token: '',
      client: MockClient((req) async => throw Exception('offline')),
    );
    await client.reportTurn('她说了一件要紧的事', '我记下了');
    await client.reportTurn('', '');
  });
}
