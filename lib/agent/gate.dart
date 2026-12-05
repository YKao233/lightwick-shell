import 'dart:async';
import 'dart:convert';

import 'package:dart_agent_core/dart_agent_core.dart';

/// 写操作的闸门。
///
/// 小助手手上的写工具已经开了（写便笺、加待办、生成报告页、记记忆），
/// 但在这一层之前，拦不拦全看模型听不听话——提示词管不住的东西，代码来管。
///
/// 分四类：每个工具自己说清楚这次调用是什么性质（见 [ToolSpec]），
/// 代码再按性质裁决，而不是看到名字就一律弹卡。
///
/// - [ToolKind.read]：只读，直接做
/// - [ToolKind.render]：只是往对话里画个东西（卡片），不碰手帐，直接做
/// - [ToolKind.routine]：能撤回的小改动（写便笺、加待办），直接做
/// - [ToolKind.write]：会在手帐里留下痕迹（报告页、划掉待办），先弹卡请她点头
/// - [ToolKind.destructive]：改/删已有的，连「同意」都不给
///
/// 「展示」和「同意」是两件事：卡片是给她看/让她选的，不是授权书；
/// 真正要她点头的只有 [ToolKind.write]。
///
/// 走 dart_agent_core 自己的 [AgentHook.beforeToolCall]：这个钩子是 await 的，
/// 在里面等 UI 不会卡坏循环，拒绝时还能给模型一句人话，让它别重试。
class GateAsk {
  final String tool;
  final String title;
  final String headline;
  final String meta;
  final String preview;
  final String confirmLabel;
  final Map<String, dynamic> args;

  const GateAsk({
    required this.tool,
    required this.title,
    this.headline = '',
    this.meta = '',
    this.preview = '',
    this.confirmLabel = '好',
    this.args = const {},
  });
}

/// 写完一条便笺的回执，页面上拿它挂「撤销」。
class WrittenNote {
  final String id;
  final String title;

  const WrittenNote({required this.id, required this.title});
}

enum GateLevel { allow, ask, block }

/// 一次工具调用的性质。由工具自己声明，不靠外面猜名字。
enum ToolKind { read, render, routine, write, destructive }

/// 工具自述。
///
/// 新加工具时只在这里补一行：它是只读、只是画个东西、还是真会改手帐。
class ToolSpec {
  const ToolSpec(this.kind, {this.label = ''});

  final ToolKind kind;

  /// 弹卡时用的动作名，比如「生成一张报告页」；留空就用工具名。
  final String label;
}

/// 手上这些工具各自是什么性质。
const Map<String, ToolSpec> toolSpecs = {
  'list_notes': ToolSpec(ToolKind.read),
  'read_note': ToolSpec(ToolKind.read),
  'search': ToolSpec(ToolKind.read),
  'list_reports': ToolSpec(ToolKind.read),
  'recall_memory': ToolSpec(ToolKind.read),
  'web_search': ToolSpec(ToolKind.read),
  'read_file': ToolSpec(ToolKind.read),
  'stock_query': ToolSpec(ToolKind.read),
  'remember': ToolSpec(ToolKind.routine),
  // 说「记一下」就该记下来；写错了有撤销兜着。
  'write_note': ToolSpec(ToolKind.routine, label: '写一条便笺'),
  // 卡片只是把东西摆到她眼前，不碰手帐，不该弹确认。
  'show_card': ToolSpec(ToolKind.render, label: '递一张卡'),
  'make_report': ToolSpec(ToolKind.write, label: '生成一张报告页'),
  // 台账改动不拦：她自己会先备份、记日志，改完在对话里报改了哪几只。
  'stock_update': ToolSpec(ToolKind.routine, label: '改持仓台账'),
  'todo': ToolSpec(ToolKind.routine, label: '记一条待办'),
  // 2026-12-05 窄工具补全：改/删已有东西一律当写入问一句；
  // 别落到下面「名字带 delete/edit 就挡」那条——拦死不如让她看代码再点头。
  'note_edit': ToolSpec(ToolKind.write, label: '改一条便笺'),
  'note_delete': ToolSpec(ToolKind.write, label: '删一条便笺'),
  'todo_update': ToolSpec(ToolKind.routine, label: '改一条待办'),
  'todo_delete': ToolSpec(ToolKind.write, label: '删一条待办'),
  'run_script': ToolSpec(ToolKind.write, label: '跑一段脚本'),
  'read_url': ToolSpec(ToolKind.read),
  'search_notes': ToolSpec(ToolKind.read),
  'video_transcribe': ToolSpec(ToolKind.read),
};

/// 名字一看就是改删的，直接挡。
const _destructiveWords = [
  'delete',
  'remove',
  'edit',
  'update',
  'rename',
  'overwrite',
];

/// 这次调用该放行、先问、还是挡住。
GateLevel levelFor(String tool, Map<String, dynamic> args) {
  final spec = toolSpecs[tool];
  if (spec != null) {
    switch (spec.kind) {
      case ToolKind.read:
      case ToolKind.render:
      case ToolKind.routine:
        // 唯一的例外：待办划掉会动到已有的东西。
        if (tool == 'todo' && (args['action'] ?? '').toString() == 'done') {
          return GateLevel.ask;
        }
        return GateLevel.allow;
      case ToolKind.write:
        return GateLevel.ask;
      case ToolKind.destructive:
        return GateLevel.block;
    }
  }
  // 没登记的工具：名字一看就是改删的，直接挡；其余先问一句。
  final low = tool.toLowerCase();
  if (_destructiveWords.any(low.contains)) return GateLevel.block;
  return GateLevel.ask;
}

/// 把参数缩成一行字：优先挑能说明「在动什么」的键，实在没有就按顺序取两个。
///
/// 弹卡上只放这一行，不把整段 JSON 摊给她看（hanako 的
/// `summarizeParams` 也是这么干的）。
String summarizeArgs(Map<String, dynamic> args) {
  if (args.isEmpty) return '';
  const preferred = [
    'action',
    'code',
    'shares',
    'path',
    'file_path',
    'command',
    'url',
    'title',
    'label',
    'query',
    'prompt',
    'id',
  ];
  final picked = <String>[];
  void take(String key, Object? value) {
    final text = (value ?? '').toString().trim();
    if (text.isEmpty) return;
    final short = text.length > 60 ? '${text.substring(0, 60)}…' : text;
    picked.add('$key：$short');
  }

  for (final key in preferred) {
    take(key, args[key]);
    if (picked.length == 2) break;
  }
  if (picked.isEmpty) {
    for (final entry in args.entries) {
      if (entry.value is Map || entry.value is List) continue;
      take(entry.key, entry.value);
      if (picked.length == 2) break;
    }
  }
  return picked.join(' · ');
}

/// 把一次工具调用说成卡片上那几行字。
GateAsk describe(String tool, Map<String, dynamic> args) {
  String text(String key) => (args[key] ?? '').toString().trim();
  switch (tool) {
    case 'make_report':
      final title = text('title');
      final category = text('category');
      return GateAsk(
        tool: tool,
        title: '要生成一张报告页',
        headline: title.isEmpty ? '（没写标题）' : '《$title》',
        meta: category.isEmpty ? '放进手帐' : '放进「$category」',
        preview: _plain(text('body')),
        confirmLabel: '生成',
        args: args,
      );
    case 'todo':
      final id = text('id');
      final title = text('title');
      return GateAsk(
        tool: tool,
        title: '要划掉一条待办',
        headline: id.isEmpty ? (title.isEmpty ? '这条待办' : title) : '待办 $id',
        meta: '划掉后不在清单里了，想留就点算了',
        confirmLabel: '划掉',
        args: args,
      );
  }
  final label = toolSpecs[tool]?.label ?? '';
  return GateAsk(
    tool: tool,
    title: label.isEmpty ? '要执行 $tool' : '要$label',
    headline: '',
    meta: '',
    preview: summarizeArgs(args),
    confirmLabel: '执行',
    args: args,
  );
}

class HandGate extends AgentHook {
  HandGate({
    required this.ask,
    this.onWritten,
    this.timeout = const Duration(seconds: 45),
    this.onAsk,
  });

  /// 弹卡请她点头；返回 true 才真的执行。
  final Future<bool> Function(GateAsk ask) ask;

  /// 写便笺成功的回执，页面据此显示「撤销」。
  final void Function(WrittenNote note)? onWritten;

  /// 超时兜底：页面那边的卡自己会 30 秒关，这里再宽一点，防止卡在奇怪的状态里。
  final Duration timeout;

  /// 只给测试和调试看：问了几次、挡了几次。
  final void Function(String tool, String action)? onAsk;

  @override
  Future<ToolCallHookResult> beforeToolCall(ToolCallHookContext context) async {
    final name = context.call.name;
    final args = _arguments(context.call.arguments);
    final level = levelFor(name, args);

    if (level == GateLevel.allow) {
      onAsk?.call(name, 'allow');
      return const ToolCallHookResult.proceed();
    }
    if (level == GateLevel.block) {
      onAsk?.call(name, 'block');
      return ToolCallHookResult.deny(
        content: [
          TextPart('这类动作不归我做：便笺和报告只能新增，不能改也不能删原来那篇。'
              '她要改的话，我可以帮她写成一条新的。'),
        ],
        isError: false,
        reason: 'blocked',
      );
    }

    var ok = false;
    try {
      ok = await ask(describe(name, args)).timeout(
        timeout,
        onTimeout: () => false,
      );
    } catch (_) {
      ok = false;
    }
    onAsk?.call(name, ok ? 'asked-ok' : 'asked-no');
    if (ok) return const ToolCallHookResult.proceed();
    return ToolCallHookResult.deny(
      content: [
        TextPart('她这次没点同意，「$name」没有执行。别反复重试，先问她要不要换个做法。'),
      ],
      isError: false,
      reason: 'declined',
    );
  }

  @override
  FutureOr<ToolResultHookResult> afterToolCall(ToolResultHookContext context) {
    final result = context.result;
    if (result.name == 'write_note' && !result.isError) {
      final note = _noteFrom(result.content);
      if (note != null) onWritten?.call(note);
    }
    return ToolResultHookResult.proceed(result: result);
  }

  Map<String, dynamic> _arguments(String raw) {
    try {
      final data = jsonDecode(raw.isEmpty ? '{}' : raw);
      return data is Map ? Map<String, dynamic>.from(data) : const {};
    } catch (_) {
      return const {};
    }
  }

  WrittenNote? _noteFrom(List<UserContentPart> content) {
    final text = content.whereType<TextPart>().map((p) => p.text).join();
    try {
      final data = jsonDecode(text);
      if (data is Map && data['ok'] == true) {
        final id = (data['id'] ?? '').toString();
        if (id.isNotEmpty) {
          return WrittenNote(id: id, title: (data['title'] ?? '').toString());
        }
      }
    } catch (_) {}
    return null;
  }
}

/// 报告正文是 HTML 片段，卡片上给她看的是剥掉标签的纯文字。
String _plain(String html) {
  var text = html
      .replaceAll(RegExp(r'<(script|style)[^>]*>.*?</\1>', dotAll: true), ' ')
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (text.length > 240) text = '${text.substring(0, 240)}…';
  return text;
}
