import 'dart:convert';
import 'dart:io';

/// 一个对话会话。
///
/// 两种档位在磁盘上各存一份：
///   · 带工具的档（工作）历史由 dart_agent_core 的 `FileStateStorage` 存成
///     `<id>.json`，因为里面还有工具调用往返，只有它自己认得；
///   · 纯聊天的档没那么多结构，就是一串「谁说的、说了什么」，存 `plain/<id>.json`。
///
/// 索引放在 `sessions.json` 里，谁也不用去翻别的文件才知道有哪些会话。
class ChatSession {
  final String id;
  String title;
  int updated; // 毫秒
  String profile;

  /// 这一串对话用的模型，像 `work/gpt-6.2-sol`。空着就是老会话，跟默认走。
  String model;
  int count; // 说过几句，列表里给个分量

  ChatSession({
    required this.id,
    required this.title,
    required this.updated,
    required this.profile,
    this.model = '',
    this.count = 0,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'updated': updated,
    'profile': profile,
    'model': model,
    'count': count,
  };

  factory ChatSession.fromJson(Object? row) {
    final m = row is Map ? row : const {};
    return ChatSession(
      id: (m['id'] ?? '').toString(),
      title: (m['title'] ?? '').toString(),
      updated: (m['updated'] is num) ? (m['updated'] as num).toInt() : 0,
      profile: (m['profile'] ?? 'work').toString(),
      model: (m['model'] ?? '').toString(),
      count: (m['count'] is num) ? (m['count'] as num).toInt() : 0,
    );
  }
}

class SessionStore {
  /// 就是之前 `FileStateStorage` 用的那个目录，老会话不用搬家。
  final String dir;

  SessionStore(this.dir);

  File get _indexFile => File('$dir/sessions.json');
  File stateFile(String id) => File('$dir/$id.json');
  File plainFile(String id) => File('$dir/plain/$id.json');

  String? _current;

  String? get current => _current;

  /// 在对话里找一句话：先比标题，再翻正文。
  ///
  /// 正文是内核存下来的 JSON（`<id>.json` 或纯聊天那档的 `plain/<id>.json`），
  /// 中文在里面是原样的 UTF-8，所以直接 contains 就够，不用先解析。
  /// 会话一多会慢一点，但几十上百条还在毫秒级。
  List<ChatSession> search(List<ChatSession> all, String query) {
    final q = query.trim();
    if (q.isEmpty) return all;
    return [
      for (final s in all)
        if (s.title.contains(q) || _bodyHas(s.id, q)) s,
    ];
  }

  bool _bodyHas(String id, String q) {
    for (final f in [stateFile(id), plainFile(id)]) {
      try {
        if (f.existsSync() && f.readAsStringSync().contains(q)) return true;
      } catch (_) {
        // 读不到就当这条没匹配，别把整张表弄坏。
      }
    }
    return false;
  }

  static String newId() {
    final ms = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    final salt = DateTime.now().microsecond.remainder(1296).toRadixString(36);
    return 'c$ms$salt';
  }

  /// 读索引。第一次跑新版时把旧版那个固定的 `handnote` 会话认领进来，
  /// 这样升级不该让她之前的聊天消失。
  List<ChatSession> load() {
    final out = <ChatSession>[];
    try {
      if (_indexFile.existsSync()) {
        final raw = jsonDecode(_indexFile.readAsStringSync());
        if (raw is Map) {
          _current = raw['current']?.toString();
          for (final row in (raw['list'] as List? ?? const [])) {
            final s = ChatSession.fromJson(row);
            if (s.id.isNotEmpty) out.add(s);
          }
        }
      }
    } catch (_) {
      // 索引坏了就当没有，下面从目录里捡回来。
    }
    if (out.isEmpty) out.addAll(_adoptLegacy());
    out.sort((a, b) => b.updated.compareTo(a.updated));
    return out;
  }

  /// 老版本只有一个写死的会话 id，长这样：`<agentDir>/handnote.json`。
  List<ChatSession> _adoptLegacy() {
    final out = <ChatSession>[];
    try {
      final d = Directory(dir);
      if (!d.existsSync()) return out;
      for (final f in d.listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        if (!name.endsWith('.json') || name == 'sessions.json') continue;
        final id = name.substring(0, name.length - 5);
        if (id.isEmpty) continue;
        final title = _titleFromState(f);
        out.add(
          ChatSession(
            id: id,
            title: title,
            updated: f.statSync().modified.millisecondsSinceEpoch,
            profile: 'work',
          ),
        );
      }
    } catch (_) {}
    if (out.isNotEmpty) {
      out.sort((a, b) => b.updated.compareTo(a.updated));
      _current = out.first.id;
      save(out);
    }
    return out;
  }

  /// 从一个 agent 状态文件里翻第一句人话当标题。
  String _titleFromState(File f) {
    try {
      final raw = jsonDecode(f.readAsStringSync());
      final history = raw is Map ? raw['history'] : null;
      final msgs = history is Map ? history['messages'] : null;
      for (final m in (msgs as List? ?? const [])) {
        if (m is! Map || m['role'] != 'user') continue;
        final parts = m['contents'];
        final buf = StringBuffer();
        for (final p in (parts as List? ?? const [])) {
          if (p is Map && p['text'] is String) buf.write(p['text']);
        }
        final text = buf.toString().trim();
        if (text.isNotEmpty) return titleOf(text);
      }
    } catch (_) {}
    return '之前的对话';
  }

  void save(List<ChatSession> list, {String? current}) {
    if (current != null) _current = current;
    final body = {
      'version': 1,
      'current': _current,
      'list': list.map((s) => s.toJson()).toList(),
    };
    try {
      Directory(dir).createSync(recursive: true);
      final tmp = File('$dir/sessions.json.tmp');
      tmp.writeAsStringSync(jsonEncode(body));
      tmp.renameSync(_indexFile.path);
    } catch (_) {
      // 存不下不影响这一轮聊天，下次再说。
    }
  }

  File chatFile(String id) => File('$dir/chat/$id.json');

  /// 这一串对话说过什么。内核管上下文，这里只管把画过的东西按原样摆回去：
  /// 图标是话（带时间、可选带一张图），过程步骤和卡片也一起存。
  List<Map<String, dynamic>> readChat(String id) {
    try {
      final f = chatFile(id);
      if (!f.existsSync()) return const [];
      final raw = jsonDecode(f.readAsStringSync());
      if (raw is! List) return const [];
      return [
        for (final row in raw)
          if (row is Map) Map<String, dynamic>.from(row),
      ];
    } catch (_) {
      return const [];
    }
  }

  void writeChat(String id, List<Map<String, dynamic>> rows) {
    try {
      final f = chatFile(id);
      if (rows.isEmpty) {
        if (f.existsSync()) f.deleteSync();
        return;
      }
      f.parent.createSync(recursive: true);
      final tmp = File('${f.path}.tmp');
      tmp.writeAsStringSync(jsonEncode(rows));
      tmp.renameSync(f.path);
    } catch (_) {}
  }

  File cardsFile(String id) => File('$dir/cards/$id.json');

  /// 卡片不进 agent 的 history（那是模型的账本，卡片是界面的东西），
  /// 单独按「第几条气泡 → 哪几张卡」存一份，重进会话照样画得出来。
  Map<int, List<dynamic>> readCards(String id) {
    try {
      final f = cardsFile(id);
      if (!f.existsSync()) return const {};
      final raw = jsonDecode(f.readAsStringSync());
      if (raw is! Map) return const {};
      final out = <int, List<dynamic>>{};
      raw.forEach((k, v) {
        final i = int.tryParse(k.toString());
        if (i != null && v is List) out[i] = v;
      });
      return out;
    } catch (_) {
      return const {};
    }
  }

  void writeCards(String id, Map<int, List<Map<String, dynamic>>> data) {
    try {
      final f = cardsFile(id);
      if (data.isEmpty) {
        if (f.existsSync()) f.deleteSync();
        return;
      }
      f.parent.createSync(recursive: true);
      final body = {
        for (final e in data.entries) '${e.key}': e.value,
      };
      final tmp = File('${f.path}.tmp');
      tmp.writeAsStringSync(jsonEncode(body));
      tmp.renameSync(f.path);
    } catch (_) {}
  }

  void delete(String id) {
    for (final f in [stateFile(id), plainFile(id), cardsFile(id), chatFile(id)]) {
      try {
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  List<Map<String, dynamic>> readPlain(String id) {
    try {
      final f = plainFile(id);
      if (!f.existsSync()) return const [];
      final raw = jsonDecode(f.readAsStringSync());
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((m) => {'me': m['me'] == true, 'text': (m['text'] ?? '').toString()})
          .toList();
    } catch (_) {
      return const [];
    }
  }

  void writePlain(String id, List<Map<String, dynamic>> msgs) {
    try {
      final f = plainFile(id);
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(jsonEncode(msgs));
    } catch (_) {}
  }
}

/// 一句话当标题：去掉换行，长了就截。
String titleOf(String text) {
  final one = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (one.isEmpty) return '新对话';
  return one.length <= 18 ? one : '${one.substring(0, 18)}…';
}
