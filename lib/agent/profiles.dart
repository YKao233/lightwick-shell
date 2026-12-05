import 'models.dart';

/// 手帐聊天的「档位」。0.31 换内核之后只剩「工作」一档：所有对话都在手机上跑
/// 内核（dart_agent_core + 8767 的 agent-core），工具也由内核调，不再有
/// 「纯聊天走服务端 /api/chat」这条路——旧模型口（/api/llm/v1、/api/claude）
/// 与网页聊天已于 2026-12-05 停用。
///
/// 这个类留着是因为对话页还要用它记标题与模型 id；新增别的档位之前先想清楚
/// 「哪些活该由内核干」。
class ChatProfile {
  final String key;
  final String label;
  final String model;
  final String api;
  final String login;
  final bool ready;
  final bool tools;

  const ChatProfile({
    required this.key,
    required this.label,
    required this.model,
    this.api = 'openai',
    this.login = 'key',
    this.ready = false,
    this.tools = false,
  });

  /// 工作在手机上跑（要工具步骤 + 记忆工具），其余走服务端的聊天口。
  bool get runsOnDevice => tools;

  /// 这档现在还发不出去：没填 key、或者 ChatGPT 还没登录。
  bool get usable => ready;

  String get kindLabel {
    if (tools) return '会翻手帐';
    if (login == 'chatgpt') return '纯聊天 · 网页登录';
    return '纯聊天';
  }

  static ChatProfile? fromJson(Object? row) {
    if (row is! Map) return null;
    final key = (row['key'] as String? ?? '').trim();
    if (key.isEmpty) return null;
    return ChatProfile(
      key: key,
      label: (row['label'] as String? ?? key).trim(),
      model: (row['model'] as String? ?? '').trim(),
      api: (row['api'] as String? ?? 'openai').trim(),
      login: (row['login'] as String? ?? 'key').trim(),
      ready: row['ready'] == true,
      tools: row['tools'] == true,
    );
  }

  static const fallback = ChatProfile(
    key: 'work',
    label: '工作',
    model: kDefaultAgentModel,
    ready: true,
    tools: true,
  );
}
