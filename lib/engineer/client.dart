import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../api.dart' show kBaseUrl, kPanelKey;

class EngineerApiException implements Exception {
  const EngineerApiException(this.status, this.message);

  final int status;
  final String message;

  @override
  String toString() => message;
}

/// Native client for the existing revisioned archives. Never retry writes.
class EngineerClient {
  EngineerClient({Uri? base, http.Client? transport, String? key})
    : _base = base ?? Uri.parse(kBaseUrl),
      _transport = transport,
      _key = key ?? kPanelKey;

  final Uri _base;
  final http.Client? _transport;
  final String _key;

  Uri url(String path) {
    final uri = _base.resolve(path);
    if (uri.origin != _base.origin || uri.userInfo.isNotEmpty) {
      throw const FormatException('档案地址不在手帐服务内');
    }
    return uri;
  }

  Map<String, String> get headers => {
    if (_key.isNotEmpty) 'Cookie': 'harness_panel=$_key',
  };

  Future<String> getDocument(String path) async {
    final transport = _transport ?? http.Client();
    try {
      final request = http.Request('GET', url(path))
        ..followRedirects = false
        ..headers.addAll({...headers, 'Accept': 'text/html'});
      final response = await transport
          .send(request)
          .timeout(const Duration(seconds: 20));
      final type = response.headers['content-type'] ?? '';
      if (response.statusCode != 200 ||
          !type.toLowerCase().startsWith('text/html')) {
        throw EngineerApiException(response.statusCode, '没有读到原件，请确认手帐授权后重试。');
      }
      final buffer = BytesBuilder(copy: false);
      await for (final part in response.stream.timeout(
        const Duration(seconds: 20),
      )) {
        if (buffer.length + part.length > 2 * 1024 * 1024) {
          throw const EngineerApiException(0, '原件过大，请打开原网页。');
        }
        buffer.add(part);
      }
      return utf8.decode(buffer.takeBytes());
    } finally {
      if (_transport == null) transport.close();
    }
  }

  Future<Map<String, dynamic>> get(String path) => _request(path);

  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body) =>
      _request(path, body);

  Future<Map<String, dynamic>> _request(
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    final transport = _transport ?? http.Client();
    try {
      final request = http.Request(body == null ? 'GET' : 'POST', url(path))
        ..followRedirects = false
        ..headers.addAll({
          ...headers,
          'Accept': 'application/json',
          'Cache-Control': 'no-cache',
          if (body != null) 'Content-Type': 'application/json; charset=utf-8',
          if (body != null) 'X-Engineer-Request': '1',
        });
      if (body != null) request.body = jsonEncode(body);
      final response = await transport
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 20));
      final status = response.statusCode;
      if (status == 401 || (status >= 300 && status < 400)) {
        throw EngineerApiException(status, '手帐登录已失效，请确认 App 的手帐授权。');
      }
      Object? data;
      try {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        // An HTML error page must never be mistaken for saved JSON.
      }
      if (status != 200 ||
          data is! Map<String, dynamic> ||
          data['ok'] == false) {
        final message = switch (data) {
          {'error': final String detail} when detail.isNotEmpty => detail,
          _ when status == 200 => '服务返回了无法识别的档案，请刷新后核对。',
          _ => '手帐服务返回 $status，请刷新后核对。',
        };
        throw EngineerApiException(status, message);
      }
      return data;
    } on TimeoutException {
      throw EngineerApiException(
        0,
        body == null ? '读取超时，请重试。' : '未收到保存结果，请先核对档案再重试。',
      );
    } on http.ClientException {
      throw EngineerApiException(
        0,
        body == null ? '连不上手帐服务，请检查网络。' : '连接中断，未确认保存；请先核对档案。',
      );
    } finally {
      if (_transport == null) transport.close();
    }
  }
}
