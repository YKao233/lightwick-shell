// 内核报错不能被吞成「这次没说话」。
//
// 2026-12-04 真机：上游 api.cenai.top 连不上，内核回 {"err":"模型没回话：..."}，
// 客户端的 onEvent 直接把 error 事件 return 掉，界面上只剩「（这次没说话，再问一次试试）」，
// 她完全不知道是网络问题还是自己点错了。这个文件钉住两件事：
//   1. {"err"} 必须抛成 CoreError，让上层说人话；
//   2. 那句人话把「超时」和「别的模型错误」分开说。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lightwick_shell/agent/agent_page.dart';
import 'package:lightwick_shell/agent/core_stream.dart';

/// 一条 200 的 SSE，把 [chunks] 按原样吐出来。
http.Client _sse(List<String> chunks) => MockClient.streaming(
  (request, bodyStream) async => http.StreamedResponse(
    Stream.fromIterable(chunks.map(utf8.encode)),
    200,
    headers: {'content-type': 'text/event-stream; charset=utf-8'},
  ),
);

void main() {
  test('内核回 {"err":...} 要抛 CoreError，别静默收尾', () async {
    final chat = CoreChat(
      baseUrl: 'http://127.0.0.1:1',
      token: 't',
      client: _sse([
        'data: {"t":"在"}\n\n',
        'data: {"err":"模型没回话：Request timed out.: Connect Timeout Error '
            '(attempted address: api.cenai.top:443, timeout: 10000ms) '
            '(UND_ERR_CONNECT_TIMEOUT)"}\n\n',
      ]),
    );
    final seen = <String>[];
    await expectLater(
      chat.stream(sid: 's', text: '在吗', onEvent: (e) => seen.add(e.text ?? '')),
      throwsA(
        isA<CoreError>()
            .having((e) => e.message, 'message', contains('模型没回话'))
            .having((e) => e.message, 'message', contains('UND_ERR_CONNECT_TIMEOUT')),
      ),
    );
    // 报错前已经吐出来的字不能丢。
    expect(seen, contains('在'));
  });

  test('药丸上选的模型要真跟着请求发给内核', () async {
    String? sent;
    http.StreamedResponse done() => http.StreamedResponse(
      Stream.fromIterable([utf8.encode('data: {"done":true}\n\n')]),
      200,
      headers: {'content-type': 'text/event-stream; charset=utf-8'},
    );
    final chat = CoreChat(
      baseUrl: 'http://127.0.0.1:1',
      token: 't',
      client: MockClient.streaming((request, bodyStream) async {
        sent = await bodyStream.bytesToString();
        return done();
      }),
    );
    await chat.stream(
      sid: 's',
      text: '在吗',
      model: 'work/gpt-6.2-sol',
      onEvent: (_) {},
    );
    expect(jsonDecode(sent!)['model'], 'work/gpt-6.2-sol');
    // 没选就不塞这个键，内核沿用默认档。
    await chat.stream(sid: 's', text: '在吗', onEvent: (_) {});
    expect((jsonDecode(sent!) as Map).containsKey('model'), isFalse);
  });

  test('发文件时 files 要原样带上；只发字就不带这个键', () async {
    String? sent;
    final chat = CoreChat(
      baseUrl: 'http://127.0.0.1:1',
      token: 't',
      client: MockClient.streaming((request, bodyStream) async {
        sent = await bodyStream.bytesToString();
        return http.StreamedResponse(
          Stream.fromIterable([utf8.encode('data: {"done":true}\n\n')]),
          200,
          headers: {'content-type': 'text/event-stream; charset=utf-8'},
        );
      }),
    );
    await chat.stream(
      sid: 's',
      text: '（看这个文件）',
      files: [
        {'name': '行程.docx', 'mime': 'application/docx', 'base64': 'AAAA'},
      ],
      onEvent: (_) {},
    );
    final body = jsonDecode(sent!) as Map;
    expect(body['files'], isA<List>());
    expect((body['files'] as List).single['name'], '行程.docx');
    expect((body['files'] as List).single['base64'], 'AAAA');

    await chat.stream(sid: 's', text: '在吗', onEvent: (_) {});
    expect((jsonDecode(sent!) as Map).containsKey('files'), isFalse);
  });

  test('正常说完只收 done，不抛', () async {
    final chat = CoreChat(
      baseUrl: 'http://127.0.0.1:1',
      token: 't',
      client: _sse(['data: {"t":"在"}\n\n', 'data: {"t":"呢"}\n\n', 'data: {"done":true}\n\n']),
    );
    final text = StringBuffer();
    await chat.stream(sid: 's', text: '在吗', onEvent: (e) => text.write(e.text ?? ''));
    expect(text.toString(), '在呢');
  });

  group('报错说人话', () {
    test('上游连不上：说成网络超时，让她过会儿再发', () {
      final msg = humanError(
        CoreError(
          '模型没回话：Request timed out.: Connect Timeout Error '
          '(attempted address: api.cenai.top:443, timeout: 10000ms) '
          '(UND_ERR_CONNECT_TIMEOUT)',
        ),
      );
      expect(msg, contains('网络超时'));
      expect(msg, contains('再发一次'));
      // 别吓她：不要说成「手机到电脑的路不通」。
      expect(msg, isNot(contains('Tailscale')));
    });

    test('上游回空：说清是空回复', () {
      final msg = humanError(CoreError('模型没出声：上游返回了空回复（不是网络断了，是模型没出声）。再发一次试试。'));
      expect(msg, contains('空回复'));
      expect(msg, contains('再发一次'));
      expect(msg, isNot(contains('这次没说话')));
    });

    test('别的模型错误：把内核带的原因原样露出来', () {
      final msg = humanError(CoreError('模型没回话：401 invalid api key'));
      expect(msg, contains('401 invalid api key'));
    });

    test('不是内核的错，走原来的老文案', () {
      expect(humanError(const FormatException('boom')), contains('再发一次'));
    });
  });
}
