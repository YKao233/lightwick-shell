import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'api.dart';

class StockServiceException implements Exception {
  const StockServiceException(this.message, {this.busy = false});

  final String message;
  final bool busy;

  @override
  String toString() => message;
}

class StockReport {
  StockReport._(Map<String, dynamic> json)
    : code = json['code'] as String,
      name = _text(json['name']),
      rating = _optionalText(json['rating']),
      card = json['card'] as bool,
      report = json['report'] as bool,
      merged = json['merged'] as bool,
      ratingDate = _optionalText(json['rating_date']),
      cardDate = _optionalText(json['card_date']),
      cardDateOnly = _optionalText(json['card_date_only']),
      reportDate = _optionalText(json['report_date']),
      mergedDate = _optionalText(json['merged_date']);

  final String code;
  final String name;
  final String? rating;
  final bool card, report, merged;

  /// Raw dates from the service. `cardDate` is the server's default shown date;
  /// `cardDateOnly` identifies the card itself.
  final String? ratingDate, cardDate, cardDateOnly, reportDate, mergedDate;
}

class StockTarget {
  const StockTarget(this.code, this.name);

  final String code;
  final String name;

  String get label => name.isEmpty || name == code ? code : '$name（$code）';
}

class StockQueueEntry extends StockTarget {
  StockQueueEntry._(Map<String, dynamic> json)
    : requestedAt = _optionalText(json['requested_at']),
      times = _integer(json['times']),
      super(_text(json['code']), _text(json['name']));

  final String? requestedAt;
  final int? times;
}

class StockGridStatus {
  StockGridStatus._(Map<String, dynamic> json)
    : running = json['running'] as bool,
      ok = json['ok'] as bool?,
      scope = _text(json['scope']),
      label = _text(json['label']),
      done = _integer(json['done'])!,
      total = _integer(json['total'])!,
      started = (json['started'] as num).toDouble(),
      elapsed = (json['elapsed'] as num).toDouble(),
      allCodes = List.unmodifiable((json['all_codes'] as List).cast<String>());

  final bool running;
  final bool? ok;
  final String scope, label;
  final int done, total;
  final double started, elapsed;
  final List<String> allCodes;
}

class StockHoldingPreviewRow extends StockTarget {
  StockHoldingPreviewRow._(Map<String, dynamic> json)
    : kind = _optionalText(json['kind']),
      shares = _integer(json['shares']),
      cost = _number(json['cost_price']),
      marketValue = _number(json['market_value']),
      changes = List.unmodifiable([
        for (final change in _maps(json['changes']))
          '${_text(change['label'])}：${change['from'] ?? '—'} → ${change['to'] ?? '—'}',
      ]),
      super(_text(json['code']), _text(json['name']));

  final String? kind;
  final int? shares;
  final num? cost, marketValue;
  final List<String> changes;
}

class StockHoldingsPreview {
  StockHoldingsPreview._({
    required this.rows,
    required this.missing,
    required this.warnings,
    required this.compared,
  });

  final List<StockHoldingPreviewRow> rows;
  final List<StockTarget> missing;
  final List<String> warnings;
  final bool compared;
}

String? _optionalText(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;
String _text(Object? value) => _optionalText(value) ?? '';
num? _number(Object? value) => value is num && value.isFinite ? value : null;
int? _integer(Object? value) => value is int ? value : null;
Iterable<Map<String, dynamic>> _maps(Object? value) => value is List
    ? value.whereType<Map<String, dynamic>>()
    : const <Map<String, dynamic>>[];

class StockService {
  StockService([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;
  static final _codePattern = RegExp(r'^[0-9]{6}$');
  static const _requestTimeout = Duration(seconds: 15);
  static const maxScreenshotBytes = 12 * 1024 * 1024;

  static bool isValidCode(String code) => _codePattern.hasMatch(code.trim());

  static String _checkedCode(String code) {
    final trimmed = code.trim();
    if (!isValidCode(trimmed)) {
      throw const StockServiceException('请输入 6 位股票代码');
    }
    return trimmed;
  }

  /// Releases the client, including an injected client. The owning route or
  /// shell should call this; StockToolsPage does not own the shared service.
  void close() => _client.close();

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse(HandApi.urlFor('api/stocks/$path'))
          .replace(queryParameters: query);

  Uri reportViewUri(String code, {String? source}) =>
      _uri('report/view', {'code': _checkedCode(code), 'src': ?source});

  Future<StockReport> report(String code) async {
    final target = _checkedCode(code);
    final json = await _get('report', {'code': target});
    _requireOk(json);
    if (json['code'] != target ||
        ['card', 'report', 'merged'].any((key) => json[key] is! bool)) {
      throw const StockServiceException('评级报告信息格式不正确');
    }
    return StockReport._(json);
  }

  Future<List<StockQueueEntry>> ratingQueue() async {
    final json = await _get('rating-queue');
    _requireOk(json);
    final rows = _checkedRows(json['queue'], '评级队列');
    if (json['queued'] != rows.length) {
      throw const StockServiceException('评级队列数量与条目不一致');
    }
    return List.unmodifiable(rows.map(StockQueueEntry._));
  }

  /// Uses the same server-defined due list as the existing web panel.
  Future<List<StockTarget>> staleRatings() async {
    final json = await _get('dashboard');
    _requireOk(json);
    final rows = _checkedRows(json['stale'], '待重评名单');
    final unique = <String, StockTarget>{};
    for (final row in rows) {
      final code = _text(row['code']);
      unique.putIfAbsent(code, () => StockTarget(code, _text(row['name'])));
    }
    return List.unmodifiable(unique.values);
  }

  Future<void> requestRating(String code, String name) async {
    final target = _checkedCode(code);
    final json = await _postJson('rating-queue', {
      'code': target,
      'name': name.trim(),
    });
    _requireOk(json);
    if (json['code'] != target || !_hasQueueReceipt(json)) _unknownReceipt();
  }

  /// Requires a concrete, non-empty list. Never uses the server's implicit
  /// fallback that would decide the stale list again at POST time.
  Future<void> requestRatings(List<StockTarget> targets) async {
    if (targets.isEmpty) throw const StockServiceException('请先选择要排队的股票');
    final names = <String, String>{};
    for (final target in targets) {
      names.putIfAbsent(_checkedCode(target.code), () => target.name.trim());
    }
    final json = await _postJson('rating-queue-all', {
      'codes': [
        for (final target in names.entries)
          {'code': target.key, 'name': target.value},
      ],
    });
    _requireOk(json);
    if (!_matchesCodes(json['added'], names.keys) || !_hasQueueReceipt(json)) {
      _unknownReceipt();
    }
  }

  Future<StockGridStatus> gridStatus() async {
    final json = await _get('recalc');
    final ok = json['ok']; // Job outcome, not success of fetching status.
    final done = _integer(json['done']);
    final total = _integer(json['total']);
    if (json['running'] is! bool ||
        !json.containsKey('ok') ||
        (ok != null && ok is! bool) ||
        !_validCodes(json['all_codes']) ||
        done == null ||
        done < 0 ||
        total == null ||
        total < 0 ||
        _number(json['started']) == null ||
        _number(json['elapsed']) == null) {
      throw const StockServiceException('网格任务状态格式不正确');
    }
    return StockGridStatus._(json);
  }

  /// Always POSTs exactly one explicit code. An empty body would start all.
  Future<void> recalcStock(String code) async {
    final target = _checkedCode(code);
    final json = await _postJson('recalc', {'code': target});
    _requireOk(json);
    if (json['scope'] != 'one' ||
        json['busy'] != false ||
        json['total'] != 1 ||
        !_matchesCodes(json['codes'], [target])) {
      _unknownReceipt();
    }
  }

  /// Calls the existing full-recalc mode. Only call after full-scope consent.
  Future<void> recalcAll() async {
    final json = await _postJson('recalc', {});
    _requireOk(json);
    final codes = json['codes'];
    if (json['scope'] != 'all' ||
        json['busy'] != false ||
        !_validCodes(codes) ||
        codes is! List ||
        codes.isEmpty ||
        json['total'] != codes.length) {
      _unknownReceipt();
    }
  }

  /// Sends a user-approved screenshot to the existing parse-only OCR endpoint.
  /// Does not expose any operation to write screenshot rows into holdings.
  Future<StockHoldingsPreview> previewHoldings(Uint8List bytes) async {
    if (bytes.length > maxScreenshotBytes || bytes.length < 64) {
      throw const StockServiceException('请选一张 12 MB 以内的有效截图');
    }
    final contentType = _imageType(bytes);
    final json = await _request(
      'POST',
      _uri('holdings/parse'),
      body: bytes,
      headers: {'Content-Type': contentType, 'X-Wall-Upload': '1'},
      timeout: const Duration(seconds: 190),
    );
    _requireOk(json);
    final rawRows = _checkedRows(json['rows'], '识别结果');
    final diff = json['diff'];
    final compared = diff is Map<String, dynamic>;
    final rows = compared ? _checkedRows(diff['items'], '识别比对') : rawRows;
    final missing = compared
        ? _checkedRows(diff['missing'], '未出现在截图的持仓')
        : const <Map<String, dynamic>>[];
    final warnings = json['warnings'];
    return StockHoldingsPreview._(
      rows: List.unmodifiable(rows.map(StockHoldingPreviewRow._)),
      missing: List.unmodifiable(
        missing.map(
          (row) => StockTarget(_text(row['code']), _text(row['name'])),
        ),
      ),
      warnings: List.unmodifiable(
        warnings is List
            ? warnings.whereType<String>().toSet()
            : const <String>[],
      ),
      compared: compared,
    );
  }

  static String _imageType(Uint8List bytes) {
    bool startsAt(int start, List<int> signature) {
      for (var i = 0; i < signature.length; i++) {
        if (bytes[start + i] != signature[i]) return false;
      }
      return true;
    }

    if (startsAt(0, [137, 80, 78, 71, 13, 10, 26, 10])) return 'image/png';
    if (startsAt(0, [255, 216, 255])) return 'image/jpeg';
    if (startsAt(0, [82, 73, 70, 70]) && startsAt(8, [87, 69, 66, 80])) {
      return 'image/webp';
    }
    throw const StockServiceException('请选 PNG、JPEG 或 WebP 格式的截图');
  }

  static bool _validCodes(Object? value) =>
      value is List &&
      value.every((code) => code is String && _codePattern.hasMatch(code));

  static bool _matchesCodes(Object? value, Iterable<String> expected) =>
      _validCodes(value) &&
      value is List &&
      value.length == expected.length &&
      value.toSet().containsAll(expected);

  static bool _hasQueueReceipt(Map<String, dynamic> json) =>
      (_integer(json['queued']) ?? 0) > 0 &&
      _optionalText(json['requested_at']) != null;

  static List<Map<String, dynamic>> _checkedRows(Object? value, String label) {
    final rows = _maps(value).toList(growable: false);
    if (value is! List ||
        rows.length != value.length ||
        rows.any(
          (r) =>
              r['code'] is! String ||
              !_codePattern.hasMatch(r['code'] as String),
        )) {
      throw StockServiceException('$label格式不正确');
    }
    return rows;
  }

  static void _requireOk(Map<String, dynamic> json) {
    if (json['ok'] == true) return;
    if (json['busy'] == true) {
      final label = _optionalText(json['label']);
      throw StockServiceException(
        label == null ? '已有网格任务运行中' : '已有网格任务运行中：$label',
        busy: true,
      );
    }
    throw StockServiceException(_optionalText(json['error']) ?? '服务未确认操作结果');
  }

  static Never _unknownReceipt() =>
      throw const StockServiceException('服务没有返回预期回执，请先刷新状态核对，不要重复提交');

  Future<Map<String, dynamic>> _get(
    String path, [
    Map<String, String>? query,
  ]) => _request('GET', _uri(path, query));

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> data,
  ) {
    final body = utf8.encode(jsonEncode(data));
    // Both mutation routes can fall back to broader scope if the JSON body
    // exceeds their read limit. Never send an oversized body.
    if (body.length > 65536) {
      throw const StockServiceException('提交名单太大，请分批确认');
    }
    return _request(
      'POST',
      _uri(path),
      body: body,
      headers: {'Content-Type': 'application/json; charset=utf-8'},
    );
  }

  Future<Map<String, dynamic>> _request(
    String method,
    Uri uri, {
    List<int>? body,
    Map<String, String> headers = const {},
    Duration timeout = _requestTimeout,
  }) async {
    final abort = Completer<void>();
    final timer = Timer(timeout, abort.complete);
    final mutation = method == 'POST' && !uri.path.endsWith('/holdings/parse');
    final request =
        http.AbortableRequest(method, uri, abortTrigger: abort.future)
          ..followRedirects = false
          ..headers.addAll({
            'Accept': 'application/json',
            'Cache-Control': 'no-store',
            ...headers,
          });
    if (body != null) request.bodyBytes = body;
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
      Map<String, dynamic>? json;
      try {
        final value = jsonDecode(utf8.decode(response.bodyBytes));
        if (value is Map<String, dynamic>) json = value;
      } on FormatException {
        // An HTML login or error page is not a successful stock response.
      }
      final status = response.statusCode;
      if (status < 200 || status >= 300) {
        final error = _optionalText(json?['error']);
        throw StockServiceException(error ?? '股票服务返回 HTTP $status');
      }
      if (json == null) {
        if (mutation) _unknownReceipt();
        throw const StockServiceException('股票服务返回的数据无法读取');
      }
      if (mutation && json['ok'] is! bool) _unknownReceipt();
      return json;
    } on TimeoutException {
      throw StockServiceException(
        mutation ? '等待回执超时，请先刷新状态核对，不要重复提交' : '股票服务响应超时',
      );
    } on http.RequestAbortedException {
      throw StockServiceException(
        mutation ? '等待回执超时，请先刷新状态核对，不要重复提交' : '股票服务响应超时',
      );
    } on http.ClientException {
      throw StockServiceException(
        mutation ? '连接中断，请先刷新状态核对，不要重复提交' : '无法连接股票服务，请检查网络',
      );
    } finally {
      timer.cancel();
    }
  }
}
