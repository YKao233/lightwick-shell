// 内核那一轮的状态：App 断线回来靠它接着看 / 补全文。
//
// 2026-12-05：她退出小花助手，SSE 一断 App 就以为那轮完了，只留「（后面断了）」；
// 其实内核还在跑、也还在落盘。这个文件钉住客户端这边：
//   1. /api/runs/<sid> 的 JSON 要能认（running / 全文 / 走过了哪些手 / 卡）；
//   2. 内核说没有这一轮（404）就安静地返回 null，不是报错；
//   3. 按停要打到 /api/runs/<sid>/stop；别的非 200 要把状态码带上来。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lightwick_shell/agent/core_stream.dart';

CoreChat _chat(
  MockClient handler, {
  String baseUrl = 'http://127.0.0.1:1',
}) => CoreChat(baseUrl: baseUrl, token: 't', client: handler);

void main() {
  test('running 的一轮要认得出全文、走过的工具和卡', () {
    final run = CoreRun.fromJson({
      'sid': 's1',
      'status': 'running',
      'text': '我看下持仓',
      'asked': '帮我看看今天要不要改单',
      'tools': [
        {'name': 'stock_positions', 'label': '查持仓'},
      ],
      'cards': [
        {
          'id': 'c1',
          'kind': 'confirm',
          'title': '挂单',
          'text': '要我挂上吗',
          'options': ['挂', '先不'],
        },
      ],
      'updatedAt': 1764777600000,
    });
    expect(run, isNotNull);
    expect(run!.running, isTrue);
    expect(run.failed, isFalse);
    expect(run.text, '我看下持仓');
    expect(run.asked, '帮我看看今天要不要改单');
    expect(run.tools, ['查持仓']);
    expect(run.cards.single.id, 'c1');
    expect(run.updatedAt, 1764777600000);
  });

  test('error / interrupted 算没跑完，done / stopped 不算', () {
    CoreRun? of(String status) =>
        CoreRun.fromJson({'status': status, 'text': '说了半句'});
    expect(of('error')!.failed, isTrue);
    expect(of('interrupted')!.failed, isTrue);
    expect(of('done')!.failed, isFalse);
    expect(of('stopped')!.failed, isFalse);
    expect(CoreRun.fromJson({'text': '没有状态'}), isNull);
  });

  test('问状态打到 /api/runs/<sid>，404 当没有这一轮', () async {
    String? hit;
    final chat = _chat(
      MockClient((request) async {
        hit = '${request.method} ${request.url.path}';
        return http.Response('', 404);
      }),
    );
    final run = await chat.runStatus('s1');
    expect(hit, 'GET /api/core/runs/s1');
    expect(run, isNull);
  });

  test('内核回来的状态要解析成 CoreRun', () async {
    final chat = _chat(
      MockClient(
        (request) async => http.Response(
          jsonEncode({
            'run': {'status': 'done', 'text': '说完了', 'asked': '在吗'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    final run = await chat.runStatus('s1');
    expect(run?.status, 'done');
    expect(run?.text, '说完了');
    expect(run?.asked, '在吗');
  });

  test('按停打到 /api/runs/<sid>/stop；不是 404 的错要带状态码', () async {
    final hits = <String>[];
    final chat = _chat(
      MockClient((request) async {
        hits.add('${request.method} ${request.url.path}');
        return http.Response('{"ok":true}', 200);
      }),
    );
    await chat.stopRun('s9');
    expect(hits, ['POST /api/core/runs/s9/stop']);

    final broken = _chat(
      MockClient((request) async => http.Response('boom', 502)),
    );
    await expectLater(
      broken.stopRun('s9'),
      throwsA(
        isA<CoreError>().having((e) => e.status, 'status', 502),
      ),
    );
  });
}
