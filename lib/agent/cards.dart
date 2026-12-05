import 'dart:convert';

import 'package:http/http.dart' as http;

/// 小助手递过来的卡片。
///
/// 两种：
/// - 选择卡（kind=choice）：几个选项让她点一下，点完把话发回给对话；
/// - 自由片段（kind=free）：一段 HTML 片段，服务端已经包成一整页，
///   走 `/api/cards/<id>` 用 WebView 画出来。
///
/// 这里只放「卡片长什么样」和「去哪儿建」，怎么画在 cards_view.dart。
class HandCardOption {
  final String label;
  final String hint;
  final String tone;

  const HandCardOption({required this.label, this.hint = '', this.tone = ''});

  factory HandCardOption.fromJson(Object? raw) {
    if (raw is String) return HandCardOption(label: raw.trim());
    if (raw is! Map) return const HandCardOption(label: '');
    return HandCardOption(
      label: (raw['label'] ?? '').toString().trim(),
      hint: (raw['hint'] ?? '').toString().trim(),
      tone: (raw['tone'] ?? '').toString().trim(),
    );
  }

  Map<String, dynamic> toJson() => {
    'label': label,
    'hint': hint,
    'tone': tone,
  };

  bool get ok => label.isNotEmpty;
}

class HandCard {
  final String id;
  final String kind;
  final String title;
  final String note;
  final String badge;
  final String mode;
  final String confirm;
  final String hint;
  final List<HandCardOption> options;

  /// 卡上要不要给「不回答」和「其他回答」两条路。问偏好、问要不要做的时候
  /// 选项常常盖不全，缺这两条就只能干看着。
  final bool allowSkip;
  final bool allowCustom;

  const HandCard({
    required this.id,
    this.kind = 'choice',
    required this.title,
    this.note = '',
    this.badge = '',
    this.mode = 'list',
    this.confirm = '',
    this.hint = '',
    this.options = const [],
    this.allowSkip = false,
    this.allowCustom = false,
  });

  bool get isFree => kind == 'free';
  bool get isChoice => !isFree;
  /// 卡上要不要画选项：自由片段没有，选择卡至少要有一个能点的。
  bool get hasOptions => options.any((o) => o.ok);

  factory HandCard.fromJson(Map raw) {
    final opts = <HandCardOption>[];
    final list = raw['options'];
    if (list is List) {
      for (final one in list) {
        final o = HandCardOption.fromJson(one);
        if (o.ok) opts.add(o);
      }
    }
    final kind = (raw['kind'] ?? 'choice').toString();
    return HandCard(
      id: (raw['id'] ?? '').toString(),
      kind: kind.isEmpty ? 'choice' : kind,
      title: (raw['title'] ?? '').toString().trim(),
      note: (raw['note'] ?? '').toString().trim(),
      badge: (raw['badge'] ?? '').toString().trim(),
      mode: (raw['mode'] ?? 'list').toString(),
      confirm: (raw['confirm'] ?? '').toString().trim(),
      hint: (raw['hint'] ?? '').toString().trim(),
      options: opts,
      allowSkip: raw['allowSkip'] == true || raw['allow_skip'] == true,
      allowCustom: raw['allowCustom'] == true || raw['allow_custom'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'title': title,
    'note': note,
    'badge': badge,
    'mode': mode,
    'confirm': confirm,
    'hint': hint,
    'allowSkip': allowSkip,
    'allowCustom': allowCustom,
    'options': options.map((o) => o.toJson()).toList(),
  };

  /// 点完选项发回去的那句话。和网页端 card 里的拼法保持一致：
  /// `标题：选项` 后面挂 ` · 补充`，服务端和模型都按这个读。
  String messageFor(HandCardOption option) {
    final base = '$title：${option.label}';
    return option.hint.isEmpty ? base : '$base · ${option.hint}';
  }

  /// 「不回答」——她没有这个偏好，或者现在不想定。
  String get skipMessage => '$title：先不答';

  /// 「其他回答」——她自己写的一句，原样带回对话。
  String customMessage(String text) => '$title：${text.trim()}';
}

class CardFailure implements Exception {
  final String message;
  const CardFailure(this.message);
  @override
  String toString() => message;
}

/// 建卡：POST /api/cards，参数和 show_card 工具一一对应。
class CardClient {
  final String baseUrl;
  final String token;
  final http.Client _client;

  CardClient({required this.baseUrl, required this.token, http.Client? client})
    : _client = client ?? http.Client();

  Map<String, String> get _headers => {
    if (token.isNotEmpty) 'Cookie': 'harness_panel=$token',
    'Cache-Control': 'no-cache',
  };

  Future<HandCard> create({
    required String title,
    String note = '',
    String badge = '',
    List<HandCardOption> options = const [],
    String mode = '',
    String hint = '',
    String html = '',
    String confirm = '',
    bool allowSkip = false,
    bool allowCustom = false,
  }) async {
    final base = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
    final body = <String, dynamic>{
      'title': title,
      'note': note,
      'badge': badge,
      'options': [for (final o in options) o.toJson()],
      if (mode.isNotEmpty) 'mode': mode,
      if (hint.isNotEmpty) 'hint': hint,
      if (html.trim().isNotEmpty) 'html': html,
      if (confirm.isNotEmpty) 'confirm': confirm,
    };
    http.Response res;
    try {
      res = await _client
          .post(
            Uri.parse('${base}api/cards'),
            headers: {..._headers, 'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const CardFailure('连不上手帐服务，卡片没递出去');
    }
    Object? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      data = null;
    }
    if (res.statusCode != 200 || data is! Map) {
      final detail = data is Map ? (data['detail'] ?? data['error']) : null;
      throw CardFailure(
        detail != null && detail.toString().trim().isNotEmpty
            ? detail.toString()
            : '卡片没递出去（${res.statusCode}）',
      );
    }
    final card = data['card'];
    if (card is! Map) throw const CardFailure('卡片没递出去，服务端回了个空');
    return HandCard.fromJson(card);
  }
}
