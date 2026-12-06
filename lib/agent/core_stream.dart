// 和 agent 内核说话：一条 SSE 请求，事件是 JSON 一行。
//
// 内核在 8767，手机上够不到，所以走网页服务同源的 /api/core/* 反代。
// 事件形状（每天真跑的那种）：
//   {"t":"字"}                       一个字块，接着往下追加
//   {"tool":"查持仓"}                 她要动手了，先把这一步说出来
//   {"card":{...}}                   递了一张卡（选择卡 / 自由片段卡）
//   {"ask":{"id":"a3f","tool":"write_note","label":"写便笺","preview":"今天想早点睡"}}
//   {"done":true}                    说完了
//   {"err":"..."}                    出错了
//
// 另外两条不走 SSE：她退出去 / App 被杀之后，回来先问内核
//   GET  /api/core/runs/<sid>       这一轮还在不在跑、说到哪了
//   POST /api/core/runs/<sid>/stop  按停它（回来也能停）
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'cards.dart';

/// 内核那一轮现在走到哪了。App 断线回来先看它：还在跑就接着看，
/// 跑完了就把本地断掉的尾巴换成全文。
class CoreRun {
  CoreRun({
    required this.status,
    required this.text,
    this.asked = '',
    this.tools = const [],
    this.cards = const [],
    this.asks = const [],
    this.error,
    this.updatedAt = 0,
  });

  /// running / done / error / stopped / interrupted（内核中途重启）
  final String status;

  /// 已经说出来的全文（内核边跑边写，断线也没停）。
  final String text;

  /// 她这一轮问的那句话（断线前本地没存住也能靠它对齐气泡）。
  final String asked;

  /// 这一轮动过的手，按她看的短语给（「查持仓」「翻股票池」）。
  final List<String> tools;

  /// 断线时丢掉的卡，靠这里补回来。
  final List<HandCard> cards;

  /// 还没点的确认（断线重连时靠它补弹底栏）。
  final List<Map<String, dynamic>> asks;

  final String? error;
  final int updatedAt;

  bool get running => status == 'running';

  bool get failed => status == 'error' || status == 'interrupted';

  static CoreRun? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final status = map['status'];
    if (status is! String || status.isEmpty) return null;
    final tools = <String>[];
    for (final item in (map['tools'] as List? ?? const [])) {
      // 桥回的是「短语字符串」；老内核回的是 {label: …}。两种都认。
      if (item is String) {
        tools.add(item);
      } else if (item is Map && item['label'] is String) {
        tools.add(item['label'] as String);
      }
    }
    final cards = <HandCard>[];
    for (final item in (map['cards'] as List? ?? const [])) {
      if (item is! Map) continue;
      final card = HandCard.fromJson(Map<String, dynamic>.from(item));
      if (card.id.isNotEmpty) cards.add(card);
    }
    final asks = <Map<String, dynamic>>[];
    for (final item in (map['asks'] as List? ?? const [])) {
      if (item is Map && item['id'] is String) asks.add(Map<String, dynamic>.from(item));
    }
    return CoreRun(
      status: status,
      text: (map['text'] ?? '').toString(),
      asked: (map['asked'] ?? '').toString(),
      tools: tools,
      cards: cards,
      asks: asks,
      error: map['error'] is String ? map['error'] as String : null,
      updatedAt: map['updatedAt'] is num ? (map['updatedAt'] as num).toInt() : 0,
    );
  }
}

/// 内核推回来的一件事。
class CoreEvent {
  CoreEvent({
    this.text,
    this.tool,
    this.card,
    this.askId,
    this.askTool,
    this.askLabel,
    this.askPreview,
    this.error,
    this.done = false,
  });

  final String? text;
  final String? tool;
  final HandCard? card;

  /// 要她点头的请求：只有服务端判成 ask 的工具才会出现。
  final String? askId;
  final String? askTool;
  final String? askLabel;
  final String? askPreview;

  final String? error;
  final bool done;

  bool get isAsk => askId != null && askTool != null;

  static CoreEvent? fromJson(Map<String, dynamic> raw) {
    if (raw['done'] == true) return CoreEvent(done: true);
    if (raw['t'] is String) return CoreEvent(text: raw['t'] as String);
    if (raw['tool'] is String) return CoreEvent(tool: raw['tool'] as String);
    if (raw['card'] is Map) {
      final card = HandCard.fromJson(Map<String, dynamic>.from(raw['card'] as Map));
      return card.id.isEmpty ? null : CoreEvent(card: card);
    }
    if (raw['ask'] is Map) {
      final ask = Map<String, dynamic>.from(raw['ask'] as Map);
      return CoreEvent(
        askId: ask['id'] as String?,
        askTool: ask['tool'] as String?,
        askLabel: ask['label'] as String? ?? '',
        askPreview: ask['preview'] as String? ?? '',
      );
    }
    if (raw['err'] is String) return CoreEvent(error: raw['err'] as String);
    return null;
  }
}

class CoreChat {
  CoreChat({required this.baseUrl, required this.token, http.Client? client})
      : _client = client ?? http.Client();

  final String baseUrl;
  final String token;
  final http.Client _client;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        'Cookie': 'harness_panel=$token',
      };

  /// 发一句话（可带图），边收边把事件交给 [onEvent]。
  ///
  /// [model] 是药丸上选的那只（形如 `work/gpt-6.2-sol`）：内核拿斜杠前那截
  /// 选上游、后面那截当模型名。以前这里没传，内核就一直用默认的，选了也不生效。
  Future<void> stream({
    required String sid,
    required String text,
    String? model,
    /// 「深度思考」开着就传 'high'，关着传 null；桥会把它翻成 ACP 的 reasoning_effort。
    String? reasoning,
    String? imageBase64,
    String? imageMime,
    List<Map<String, String>>? files,
    required void Function(CoreEvent event) onEvent,
  }) async {
    final body = <String, dynamic>{
      'sid': sid,
      'text': text,
      if (model != null && model.trim().isNotEmpty) 'model': model.trim(),
      if (reasoning != null && reasoning.isNotEmpty) 'reasoning': reasoning,
      if (imageBase64 != null) 'image': {'mime': imageMime ?? 'image/jpeg', 'base64': imageBase64},
      // 文件（docx/pdf/xlsx…）：内核落盘到 日常/上传/，再把路径拼给她。
      if (files != null && files.isNotEmpty) 'files': files,
    };
    final request = http.Request('POST', Uri.parse('$baseUrl/api/core/chat'))
      ..headers.addAll(_headers)
      ..body = jsonEncode(body);

    final response = await _client.send(request);
    if (response.statusCode != 200) {
      final raw = await response.stream.bytesToString();
      throw CoreError(raw.isEmpty ? '内核没回话（${response.statusCode}）' : _detail(raw, response.statusCode), status: response.statusCode);
    }

    var buffer = '';
    await for (final chunk in response.stream.transform(utf8.decoder)) {
      buffer += chunk;
      while (true) {
        final cut = buffer.indexOf('\n');
        if (cut < 0) break;
        final line = buffer.substring(0, cut).trimRight();
        buffer = buffer.substring(cut + 1);
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty) continue;
        final decoded = jsonDecode(payload);
        if (decoded is! Map) continue;
        final event = CoreEvent.fromJson(Map<String, dynamic>.from(decoded));
        if (event == null) continue;
        onEvent(event);
        // 内核报错千万别静默收尾：上游超时、没 key、模型挂了都会走这里，
        // 吞掉就只剩「这次没说话」，她根本没法判断要不要重发。
        if (event.error != null) throw CoreError(event.error!);
        if (event.done) return;
      }
    }
  }

  /// 回一句「行」或「不行」。内核那边最多等 60 秒。
  Future<void> approve(String id, bool allow) async {
    final response = await _client.post(
      Uri.parse('$baseUrl/api/core/approve'),
      headers: _headers,
      body: jsonEncode({'id': id, 'allow': allow}),
    );
    if (response.statusCode != 200) {
      throw CoreError('确认没送出去（${response.statusCode}）', status: response.statusCode);
    }
  }

  Map<String, String> get _jsonHeaders => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Cookie': 'harness_panel=$token',
      };

  /// 问内核：这一轮还在不在跑、说到哪了。没跑过/没记录就回 null。
  Future<CoreRun?> runStatus(String sid) async {
    final response = await _client.get(Uri.parse('$baseUrl/api/core/runs/$sid'), headers: _jsonHeaders);
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw CoreError('拿不到这一轮的状态（${response.statusCode}）', status: response.statusCode);
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map) return null;
    return CoreRun.fromJson(decoded['run']);
  }

  /// 按停后台那一轮。她退出去过、SSE 早断了，也照样停得下。
  Future<void> stopRun(String sid) async {
    final response = await _client.post(
      Uri.parse('$baseUrl/api/core/runs/$sid/stop'),
      headers: _jsonHeaders,
      body: '{}',
    );
    if (response.statusCode == 404) return; // 已经停了
    if (response.statusCode != 200) {
      throw CoreError('没停成（${response.statusCode}）', status: response.statusCode);
    }
  }

  void close() => _client.close();
}

String _detail(String raw, int status) {
  try {
    final body = jsonDecode(raw);
    if (body is Map) {
      final detail = body['detail'] ?? body['error'];
      if (detail is String && detail.isNotEmpty) return detail;
    }
  } catch (_) {}
  return '内核回了 ${status}';
}

class CoreError implements Exception {
  CoreError(this.message, {this.status});
  final String message;

  /// HTTP 状态码（409 表示「这一串还在跑」）。
  final int? status;
  @override
  String toString() => message;
}
