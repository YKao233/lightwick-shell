import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// 便笺留在本机的两个小文件：还没同步上去的底稿，和图片的原始宽高比。
///
/// 都放在 `filesDir/notes/`（和 settings 是兄弟目录）；问不到 filesDir 就退回
/// 系统临时目录——那意味着这次写的东西重启就没了，但至少不会把页面搞崩。
class NoteLocal {
  const NoteLocal._();

  static const _channel = MethodChannel('com.lightwick.handbook/paths');
  static String? _dir;

  static Future<String> dir() async {
    final cached = _dir;
    if (cached != null) return cached;
    var base = '${Directory.systemTemp.path}/lightwick';
    try {
      final d = await _channel.invokeMethod<String>('filesDir');
      if (d != null && d.isNotEmpty) base = d;
    } catch (_) {}
    final path = '$base/notes';
    try {
      Directory(path).createSync(recursive: true);
    } catch (_) {}
    return _dir = path;
  }

  static Future<File> _file(String name) async => File('${await dir()}/$name');

  // ---- 图片宽高比 --------------------------------------------------------
  //
  // markdown 里只有 `![](/api/note/image/xxx.jpg)`，存不下尺寸；而图片块的高度
  // 要等解码完才知道，解码前那一块是空的、下面的字会被顶下去。所以插图 / 加载
  // 成功时把 h/w 记在本地，下次读便笺先按它把位置占好。

  static final Map<String, double> _ratios = {};

  /// 同步取：build 的时候要用，不能等 IO。
  static double? ratioOf(String url) => _ratios[url];

  static Future<void> loadRatios() async {
    try {
      final f = await _file('image-ratios.json');
      if (!await f.exists()) return;
      final raw = jsonDecode(await f.readAsString());
      if (raw is! Map) return;
      raw.forEach((k, v) {
        if (v is num && v.toDouble() > 0) _ratios['$k'] = v.toDouble();
      });
    } catch (_) {
      // 文件坏了当没有，下次重记。
    }
  }

  static void putRatio(String url, double ratio) {
    if (url.isEmpty || ratio.isNaN || ratio <= 0) return;
    if ((_ratios[url] ?? 0) == ratio) return;
    _ratios[url] = ratio;
    _writeRatios();
  }

  static Future<void> _writeRatios() async {
    try {
      await (await _file('image-ratios.json'))
          .writeAsString(jsonEncode(_ratios), flush: true);
    } catch (_) {}
  }

  // ---- 底稿 --------------------------------------------------------------

  /// 新建的便笺还没有 id，统一记在 `new` 上；第一次存成功就删掉。
  static String draftKey(String? id) => (id == null || id.isEmpty) ? 'new' : id;

  static Future<void> saveDraft(
    String key, {
    required String title,
    required String body,
    int? rev,
  }) async {
    try {
      await (await _file('draft-$key.json')).writeAsString(
        jsonEncode({
          'title': title,
          'body': body,
          'rev': rev,
          'at': DateTime.now().toIso8601String(),
        }),
        flush: true,
      );
    } catch (_) {}
  }

  static Future<void> clearDraft(String key) async {
    try {
      final f = await _file('draft-$key.json');
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// 打开便笺时读底稿。只有和当前服务端那一版（rev 相同）的底稿才认：
  /// rev 对不上说明服务端已经往前走了，拿旧稿盖上去就是倒车。
  static Future<Map<String, String>?> readDraft(String key, {int? rev}) async {
    try {
      final f = await _file('draft-$key.json');
      if (!await f.exists()) return null;
      final raw = jsonDecode(await f.readAsString());
      if (raw is! Map) return null;
      if ((raw['rev'] as num?)?.toInt() != rev) return null;
      final title = '${raw['title'] ?? ''}';
      final body = '${raw['body'] ?? ''}';
      if (title.trim().isEmpty && body.trim().isEmpty) return null;
      return {'title': title, 'body': body};
    } catch (_) {
      return null;
    }
  }
}
