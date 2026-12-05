import 'dart:convert';

import 'package:http/http.dart' as http;

import '../api.dart';

/// 小助手能选的模型。
///
/// 以前这里是一张写死的名字表，加一个模型就得重打包。现在清单由服务端的
/// `/api/agent/models` 给：它那边知道有哪几个上游、哪个还没填 key。
///
/// id 带供应商前缀——`work/gpt-5.6-sol`、`claude/claude-sonnet-5-5`。
/// 前缀不是装饰：服务端靠它决定这次请求发去哪个上游。模型本身还是走
/// App 自己的 agent 循环，工具在手机上跑，所以换了模型也能继续翻手帐。
class AgentModel {
  final String id;
  final String label;
  final String provider;
  final String note;

  /// 能不能在这台手机上带工具跑。纯聊天档是 false，选到也翻不了手帐。
  final bool tools;
  final bool ready;

  /// 没就绪的原因：no_key / no_login / no_model，服务端给的。
  final String reason;

  const AgentModel({
    required this.id,
    required this.label,
    this.provider = '',
    this.note = '',
    this.tools = true,
    this.ready = true,
    this.reason = '',
  });

  /// 选择器里分组用的名字。服务端的 provider 本来就是给人看的（「赛奈云」）。
  String get vendor => provider.isEmpty ? '其他' : provider;

  /// 没就绪时那行小字。
  String get blockedLabel => switch (reason) {
    'no_key' => '还没填 key',
    'no_login' => '还没登录',
    'no_model' => '这家还没模型',
    _ => '没用上',
  };

  /// 药丸上显示的样子：`gpt-5.6-sol`、`claude-sonnet-5-5`。
  String get short => label.isNotEmpty ? label : shortModelName(id);

  static AgentModel? fromJson(Object? row) {
    if (row is! Map) return null;
    final id = (row['id'] as String? ?? '').trim();
    if (id.isEmpty) return null;
    return AgentModel(
      id: id,
      label: (row['label'] as String? ?? '').trim(),
      provider: (row['provider'] as String? ?? '').trim(),
      note: (row['note'] as String? ?? '').trim(),
      tools: row['tools'] != false,
      ready: row['ready'] != false,
      reason: (row['reason'] as String? ?? '').trim(),
    );
  }

  /// 拉不到清单时的兜底：跟默认模型一致，免得上不了网时药丸上写着旧名字。
  static const fallback = AgentModel(
    id: 'work/gpt-6.2-sol',
    label: 'gpt-6.2-sol',
    provider: '赛奈云',
  );
}

/// 没选过的时候用这个（2026-11-30 起换到 gpt-6.2-sol）。
const String kDefaultAgentModel = 'work/gpt-6.2-sol';

/// 头部小药丸上的短名字。gpt 系省掉 `gpt-` 前缀（跟以前一样），
/// 别的（`claude-sonnet-5-5`、`gemini-3.1-pro`）原样显示——这几家去了前缀就认不出来了。
String shortModelName(String id) {
  final raw = id.contains('/') ? id.split('/').last : id;
  if (raw.startsWith('gpt-')) return raw.substring(4);
  return raw;
}

class AgentModels {
  /// 从服务端拉模型清单。拉不到就只留一个兜底模型——断网时页面照样能开，
  /// 别因为一个 GET 失败就把整个小助手挡在门外。
  static Future<List<AgentModel>> load({http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final base = kBaseUrl.endsWith('/') ? kBaseUrl : '$kBaseUrl/';
      final res = await c
          .get(
            Uri.parse('${base}api/agent/models'),
            headers: {
              if (kPanelKey.isNotEmpty) 'Cookie': 'harness_panel=$kPanelKey',
              'Cache-Control': 'no-cache',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return const [AgentModel.fallback];
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (body is! Map || body['models'] is! List) {
        return const [AgentModel.fallback];
      }
      final out = (body['models'] as List)
          .map(AgentModel.fromJson)
          .whereType<AgentModel>()
          .toList(growable: false);
      return out.isEmpty ? const [AgentModel.fallback] : out;
    } catch (_) {
      return const [AgentModel.fallback];
    } finally {
      if (client == null) c.close();
    }
  }
}
