import 'dart:async';
import 'dart:convert';

import 'package:dart_agent_core/dart_agent_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/gate.dart';

void main() {
  late StatefulAgent agent;

  setUp(() {
    agent = StatefulAgent(
      name: 'gate_test',
      client: OpenAIClient(apiKey: 'test', baseUrl: 'http://127.0.0.1:9/v1'),
      modelConfig: ModelConfig(model: 'test'),
      state: AgentState(sessionId: 'gate-test'),
      tools: const [],
    );
  });

  ToolCallHookContext call(
    String name, [
    Map<String, dynamic> args = const {},
  ]) {
    return ToolCallHookContext(
      agent,
      call: FunctionCall(id: 'c1', name: name, arguments: jsonEncode(args)),
      modelMessage: ModelMessage(model: 'test'),
      availableTools: const [],
    );
  }

  String textOf(ToolCallHookResult r) {
    return (r.syntheticContent ?? const <UserContentPart>[])
        .whereType<TextPart>()
        .map((p) => p.text)
        .join();
  }

  group('档位', () {
    test('写便笺、加待办、记记忆、只读都免问', () {
      for (final tool in [
        'list_notes',
        'read_note',
        'search',
        'list_reports',
        'remember',
        'recall_memory',
        'web_search',
        'read_file',
        'stock_query',
        'write_note',
        // 卡片只是摆到她眼前，不是授权书，不该弹确认。
        'show_card',
      ]) {
        expect(levelFor(tool, const {}), GateLevel.allow, reason: tool);
      }
      expect(
        levelFor('todo', const {'action': 'add'}),
        GateLevel.allow,
      );
    });

    test('报告页和划掉待办先问', () {
      expect(levelFor('make_report', const {}), GateLevel.ask);
      expect(levelFor('todo', const {'action': 'done'}), GateLevel.ask);
      expect(levelFor('some_new_tool', const {}), GateLevel.ask);
    });

    test('没登记的工具：预览是「键：值」，不是一整段 JSON', () {
      final ask = describe('some_new_tool', {
        'path': '/tmp/a.md',
        'note': 'x' * 200,
        'flag': true,
      });
      expect(ask.title, '要执行 some_new_tool');
      expect(ask.preview, startsWith('path：/tmp/a.md'));
      expect(ask.preview, isNot(contains('{')));
      expect(ask.preview.length, lessThan(140));
    });

    test('卡片自述是「画个东西」，报告是「写进去」', () {
      expect(toolSpecs['show_card']!.kind, ToolKind.render);
      expect(toolSpecs['make_report']!.kind, ToolKind.write);
      expect(describe('show_card', const {'title': '早上先做哪件'}).title, '要递一张卡');
    });

    test('参数摘要只挑说清楚的那两个', () {
      expect(summarizeArgs(const {}), '');
      expect(
        summarizeArgs(const {'title': '周回顾', 'category': '记录', 'body': '<p>x</p>'}),
        'title：周回顾',
      );
      expect(
        summarizeArgs(const {'url': 'https://a.b', 'note': 'n'}),
        'url：https://a.b',
      );
      expect(summarizeArgs(const {'ids': [1, 2]}), '');
    });

    test('改删类直接挡，不管参数', () {
      for (final tool in [
        'delete_note',
        'edit_note',
        'update_note',
        'rename_album',
        'remove_photo',
        'overwrite_note',
      ]) {
        expect(levelFor(tool, const {}), GateLevel.block, reason: tool);
      }
    });
  });

  group('beforeToolCall', () {
    test('免问的直接放行，不弹卡', () async {
      var asked = 0;
      final gate = HandGate(
        ask: (_) async {
          asked += 1;
          return true;
        },
      );
      final result = await gate.beforeToolCall(call('write_note', {'title': '记一下'}));
      expect(result.action, ToolCallHookAction.proceed);
      expect(asked, 0);
    });

    test('点了同意就放行', () async {
      GateAsk? shown;
      final gate = HandGate(
        ask: (ask) async {
          shown = ask;
          return true;
        },
      );
      final result = await gate.beforeToolCall(
        call('make_report', {'title': '周回顾', 'category': '记录', 'body': '<p>正文</p>'}),
      );
      expect(result.action, ToolCallHookAction.proceed);
      expect(shown?.headline, '《周回顾》');
      expect(shown?.meta, '放进「记录」');
      expect(shown?.preview, '正文');
    });

    test('点了算了就不执行，还给模型一句人话', () async {
      final gate = HandGate(ask: (_) async => false);
      final result = await gate.beforeToolCall(call('make_report', {'title': 'x'}));
      expect(result.action, ToolCallHookAction.deny);
      expect(result.syntheticIsError, isFalse);
      expect(textOf(result), contains('没点同意'));
      expect(textOf(result), contains('make_report'));
    });

    test('卡一直不点，超时按拒绝算', () async {
      final gate = HandGate(
        ask: (_) => Completer<bool>().future,
        timeout: const Duration(milliseconds: 30),
      );
      final result = await gate.beforeToolCall(call('make_report', {'title': 'x'}));
      expect(result.action, ToolCallHookAction.deny);
      expect(textOf(result), contains('没点同意'));
    });

    test('改删类不弹卡，直接挡', () async {
      var asked = 0;
      final gate = HandGate(
        ask: (_) async {
          asked += 1;
          return true;
        },
      );
      final result = await gate.beforeToolCall(call('delete_note', {'id': 'n1'}));
      expect(result.action, ToolCallHookAction.deny);
      expect(asked, 0);
      expect(textOf(result), contains('只能新增'));
    });

    test('参数不是合法 JSON 也不会崩，默认当空对象', () async {
      GateAsk? shown;
      final gate = HandGate(
        ask: (ask) async {
          shown = ask;
          return true;
        },
      );
      final ctx = ToolCallHookContext(
        agent,
        call: FunctionCall(id: 'c1', name: 'make_report', arguments: 'not json'),
        modelMessage: ModelMessage(model: 'test'),
        availableTools: const [],
      );
      final result = await gate.beforeToolCall(ctx);
      expect(result.action, ToolCallHookAction.proceed);
      expect(shown?.headline, '（没写标题）');
    });
  });

  group('afterToolCall', () {
    ToolResultHookContext resultCtx(
      String name,
      String text, {
      bool isError = false,
    }) {
      return ToolResultHookContext(
        agent,
        result: FunctionExecutionResult(
          id: 'c1',
          name: name,
          isError: isError,
          arguments: '{}',
          content: [TextPart(text)],
        ),
        modelMessage: ModelMessage(model: 'test'),
      );
    }

    test('写便笺成功，把 id 和标题交给页面挂撤销', () async {
      WrittenNote? written;
      final gate = HandGate(
        ask: (_) async => true,
        onWritten: (note) => written = note,
      );
      await gate.afterToolCall(
        resultCtx('write_note', jsonEncode({'ok': true, 'id': 'n123', 'title': '11-30 照片'})),
      );
      expect(written?.id, 'n123');
      expect(written?.title, '11-30 照片');
    });

    test('写失败不挂撤销', () async {
      WrittenNote? written;
      final gate = HandGate(
        ask: (_) async => true,
        onWritten: (note) => written = note,
      );
      await gate.afterToolCall(
        resultCtx('write_note', jsonEncode({'ok': false}), isError: true),
      );
      expect(written, isNull);
    });

    test('别的工具不碰撤销', () async {
      WrittenNote? written;
      final gate = HandGate(
        ask: (_) async => true,
        onWritten: (note) => written = note,
      );
      await gate.afterToolCall(
        resultCtx('make_report', jsonEncode({'ok': true, 'id': 'r1'})),
      );
      expect(written, isNull);
    });
  });

  group('describe', () {
    test('报告正文剥掉 HTML 和脚本', () {
      final ask = describe('make_report', {
        'title': '周回顾',
        'category': '记录',
        'body': '<style>b{}</style><p>第一段&nbsp;<b>加粗</b></p><script>alert(1)</script><p>第二段</p>',
      });
      expect(ask.preview, isNot(contains('<')));
      expect(ask.preview, isNot(contains('alert')));
      expect(ask.preview, contains('第一段'));
      expect(ask.preview, contains('第二段'));
    });

    test('太长的正文截到 240 字', () {
      final ask = describe('make_report', {'title': 'x', 'body': '正' * 400});
      expect(ask.preview.length, lessThanOrEqualTo(241));
      expect(ask.preview.endsWith('…'), isTrue);
    });

    test('划待办说清后果', () {
      final ask = describe('todo', {'action': 'done', 'id': 't9'});
      expect(ask.confirmLabel, '划掉');
      expect(ask.meta, contains('不在清单里'));
    });
  });
}
