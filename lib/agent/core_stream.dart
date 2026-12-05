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
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'cards.dart';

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
    String? imageBase64,
    String? imageMime,
    List<Map<String, String>>? files,
    required void Function(CoreEvent event) onEvent,
  }) async {
    final body = <String, dynamic>{
      'sid': sid,
      'text': text,
      if (model != null && model.trim().isNotEmpty) 'model': model.trim(),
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
      throw CoreError(raw.isEmpty ? '内核没回话（${response.statusCode}）' : _detail(raw, response.statusCode));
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
      throw CoreError('确认没送出去（${response.statusCode}）');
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
  CoreError(this.message);
  final String message;
  @override
  String toString() => message;
}
