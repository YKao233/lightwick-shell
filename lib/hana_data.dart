import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api.dart';
import 'stock_snapshot.dart';

typedef HanaProjects = ({int active, int? pending, int? working});
typedef HanaStock = ({double? dayPct, List<double> turnover});
typedef HanaEngineer = ({int? reports, int? cases, int? learning});
typedef HanaPhotos = ({int total, List<String> thumbnails});
typedef HanaPhotography = ({int? photos, int? categories, int? plans});

class HanaSearchHit {
  final String title;
  final String path;
  final String detail;
  final String? noteId;
  final String date;

  const HanaSearchHit({
    required this.title,
    required this.path,
    this.detail = '',
    this.noteId,
    this.date = '',
  });
}

/// Each card loads its own established data source. Unavailable counts are null,
/// not zero; a missing or protected feed must never look like a real number.
class HanaApi {
  HanaApi([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;
  void close() => _client.close();

  Future<Map<String, Object?>> _json(
    String path, {
    Map<String, String>? query,
    bool protected = false,
  }) async {
    if (protected && kPanelKey.isEmpty) return const {};
    final res = await _client
        .get(
          Uri.parse(HandApi.urlFor(path)).replace(queryParameters: query),
          headers: {
            'Cache-Control': 'no-cache',
            if (protected) 'Cookie': 'harness_panel=$kPanelKey',
          },
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) throw HandApiError('服务回了 ${res.statusCode}');
    final body = res.bodyBytes.length > 500000
        ? await compute(_decodeMap, res.bodyBytes)
        : _decodeMap(res.bodyBytes);
    if (body == null) throw const HandApiError('列表格式看不懂');
    return body;
  }

  Future<Map<String, Object?>> _available(
    String path, {
    bool protected = false,
  }) async {
    try {
      return await _json(path, protected: protected);
    } catch (_) {
      return const {};
    }
  }

  Future<HanaProjects?> projects() async {
    final body = await _available(
      'reports/项目面板/data/snapshot.json',
      protected: true,
    );
    return parseHanaProjects(body);
  }

  Future<StockSnapshot> stockSnapshot({
    DateTime? now,
    bool refreshThs = false,
  }) async {
    final body = await _json(
      'api/stocks/dashboard',
      query: refreshThs ? {'refresh': '1'} : null,
    );
    return StockSnapshot.fromJson(body, now: now ?? DateTime.now());
  }

  Future<HanaStock?> stock() async {
    final body = await _available('api/stocks/dashboard');
    if (body['ok'] != true) return null;
    final value = _map(body['summary'])['day_pnl_pct'];
    final heat = _map(body['heat']);
    final series = heat['series'];
    return (
      dayPct: value is num && value.isFinite ? value.toDouble() : null,
      turnover: [
        if (heat['ok'] != false && series is List)
          for (final point in series.whereType<num>())
            if (point.isFinite && point >= 0) point.toDouble(),
      ],
    );
  }

  Future<HanaEngineer?> engineer() async {
    Future<int?> count(String endpoint, String key) async {
      final data = await _available('api/engineer/$endpoint', protected: true);
      return _count(data[key]);
    }

    final values = await Future.wait([
      count('reports', 'reports'),
      count('process', 'cases'),
      count('learning', 'notes'),
    ]);
    if (values.every((value) => value == null)) return null;
    return (reports: values[0], cases: values[1], learning: values[2]);
  }

  Future<HanaPhotos?> photos() async {
    final body = await _available('reports/照片墙/photos.json');
    return parseHanaPhotos(body);
  }

  Future<HanaPhotography?> photography() async {
    final body = await _available('reports/摄影笔记/notes.json');
    if (body.isEmpty) return null;
    return (
      photos: _integer(body['photos']),
      categories: _integer(body['cats']),
      plans: _integer(body['plans']),
    );
  }

  Future<List<HanaSearchHit>> search(String query) async {
    final data = await _json('api/search', query: {'q': query, 'limit': '12'});
    final result = data['results'];
    if (result is! List) return const [];
    final hits = <HanaSearchHit>[];
    for (final item in result.whereType<Map<String, Object?>>()) {
      final path = _string(item['path']);
      final note = item['kind'] == 'note';
      final id = _string(item['id']);
      if (note ? id.isEmpty : !_localReportPath(path)) continue;
      final title = _string(item['title']).trim();
      hits.add(
        HanaSearchHit(
          title: title.isEmpty ? '未命名' : title,
          path: path,
          detail: _string(item['hit']).replaceAll(RegExp(r'\[\[|\]\]'), ''),
          noteId: note ? id : null,
          date: _string(item['date']),
        ),
      );
    }
    return hits;
  }
}

bool _localReportPath(String path) {
  final uri = Uri.tryParse(path);
  return uri != null &&
      !uri.hasScheme &&
      !uri.hasAuthority &&
      !uri.pathSegments.contains('..') &&
      uri.pathSegments.firstOrNull == 'reports';
}

Map<String, Object?>? _decodeMap(List<int> body) {
  final decoded = jsonDecode(utf8.decode(body));
  return decoded is Map<String, Object?> ? decoded : null;
}

Map<String, Object?> _map(Object? data) =>
    data is Map<String, Object?> ? data : const {};
String _string(Object? data) => data is String ? data : '';
int? _count(Object? data) => data is List ? data.length : null;
int? _integer(Object? data) => data is int && data >= 0 ? data : null;

List<String> _editedAlbumKeys(Object? albums) {
  if (albums is! List) return const [];
  for (final album in albums.whereType<Map>()) {
    final dir = _string(album['dir']);
    final name = _string(album['name']);
    if (name != '修图' && !dir.contains('修图')) continue;
    final id = album['id'];
    if (id != null) return ['$id'];
  }
  return const [];
}

@visibleForTesting
HanaProjects? parseHanaProjects(Map<String, Object?> body) {
  final projects = body['projects'];
  if (projects is! List) return null;
  var active = 0;
  var pending = 0;
  var working = 0;
  var havePending = true;
  var haveWorking = true;
  var haveStatus = projects.isEmpty;
  for (final row in projects) {
    final project = _map(_map(_map(row)['state'])['project']);
    final status = project['status'];
    if (status is String && status.isNotEmpty) haveStatus = true;
    if (status != 'active') continue;
    active++;
    final tasks = _map(project['tasks']);
    final p = _count(tasks['pending']);
    final w = _count(tasks['inProgress']);
    if (p == null) havePending = false;
    if (w == null) haveWorking = false;
    pending += p ?? 0;
    working += w ?? 0;
  }
  if (!haveStatus) return null;
  return (
    active: active,
    pending: havePending ? pending : null,
    working: haveWorking ? working : null,
  );
}

@visibleForTesting
HanaPhotos? parseHanaPhotos(Map<String, Object?> body) {
  final photos = body['photos'];
  if (photos is! List) return null;
  final firstByAlbum = <Object?, String>{};
  final photoIds = <String>{};
  for (final row in photos) {
    if (row is! List || row.isEmpty) continue;
    final id = row.first;
    if (id is! String || !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) continue;
    photoIds.add(id);
    if (row.length > 5) firstByAlbum.putIfAbsent(row[5], () => id);
  }
  final ids = <String>[];
  void add(String id) {
    if (photoIds.contains(id) && !ids.contains(id)) ids.add(id);
  }

  // 优先用「修图」相册：先按精选顺序，再用该卷的其余照片补足。
  final picks = _map(body['picks']);
  for (final albumKey in _editedAlbumKeys(body['albums'])) {
    final chosen = picks[albumKey];
    if (chosen is List) chosen.whereType<String>().forEach(add);
    for (final row in photos) {
      if (row is! List || row.length < 6 || '${row[5]}' != albumKey) continue;
      final id = row.first;
      if (id is String) add(id);
    }
  }
  if (ids.isEmpty) {
    for (final chosen in picks.values) {
      if (chosen is List) chosen.whereType<String>().forEach(add);
    }
    firstByAlbum.values.forEach(add);
    photoIds.take(3).forEach(add);
  }
  return (
    total: photoIds.length,
    thumbnails: [
      for (final id in ids.take(3))
        HandApi.urlFor('reports/照片墙/thumbs/$id.jpg'),
    ],
  );
}
