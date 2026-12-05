import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'api.dart';
import 'note_editor_page.dart';
import 'note_local.dart';
import 'note_ink.dart';
import 'theme.dart';

/// 一条便笺的元信息（列表用，不含正文）。
class NoteMeta {
  final String id;
  final String title;
  final String preview;
  final int chars;
  final int mtime;
  final String date;
  final String time;

  const NoteMeta({
    required this.id,
    required this.title,
    required this.preview,
    required this.chars,
    required this.mtime,
    required this.date,
    required this.time,
  });

  factory NoteMeta.fromJson(Map<String, dynamic> j) => NoteMeta(
    id: (j['id'] as String?) ?? '',
    title: (j['title'] as String?) ?? '',
    preview: (j['preview'] as String?) ?? '',
    chars: (j['chars'] as num?)?.toInt() ?? 0,
    mtime: (j['mtime'] as num?)?.toInt() ?? 0,
    date: (j['date'] as String?) ?? '',
    time: (j['time'] as String?) ?? '',
  );

  String get displayTitle {
    if (title.trim().isNotEmpty) return title.trim();
    final line = preview.split('\n').first.trim();
    return line.isEmpty ? '无题' : line;
  }

  /// 没写标题时 [displayTitle] 借了开头一行，这里就别再把同一行当摘要重复一遍。
  String get displayPreview {
    final lines = preview
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (title.trim().isEmpty && lines.isNotEmpty) lines.removeAt(0);
    return lines.join(' ').trim();
  }
}

/// 搜索命中的一条便笺（可以不在当前这一天）。[snippet] 里服务器已经用
/// `[[` `]]` 圈出了命中的字，页面上把那一段加底色。
class NoteHit {
  final String id;
  final String title;
  final String date;
  final String snippet;

  const NoteHit({
    required this.id,
    required this.title,
    required this.date,
    required this.snippet,
  });

  factory NoteHit.fromJson(Map<String, dynamic> j) => NoteHit(
    id: '${j['id'] ?? ''}',
    title: '${j['title'] ?? ''}',
    date: '${j['date'] ?? ''}',
    snippet: '${j['hit'] ?? ''}',
  );

  /// 便笺大多没写标题，服务器就用文件名兜底成「便笺」；那种时候拿开头一行当标题。
  String get displayTitle {
    final t = title.trim();
    if (t.isNotEmpty && t != '便笺') return t;
    final line = snippet
        .replaceAll('[[', '')
        .replaceAll(']]', '')
        .replaceAll('\n', ' ')
        .trim();
    if (line.isEmpty) return '便笺';
    return line.length > 26 ? '${line.substring(0, 26)}…' : line;
  }
}

class NotesApi {
  static Future<List<NoteMeta>> list() async {
    final r = await http
        .get(
          Uri.parse('${kBaseUrl}api/note/list'),
          headers: const {'Cache-Control': 'no-cache'},
        )
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final d = jsonDecode(utf8.decode(r.bodyBytes));
    final notes = (d is Map ? d['notes'] : null);
    if (notes is! List) throw Exception('便笺列表格式看不懂');
    return notes
        .whereType<Map<String, dynamic>>()
        .map(NoteMeta.fromJson)
        .where((n) => n.id.isNotEmpty)
        .toList(growable: false);
  }

  /// 全文搜便笺：走电脑那边的 `/api/search`（索引在 `.cache/search.db`，按 mtime
  /// 增量更新），只取 `kind=note`。报告不在这里搜——那是另一条路。
  static Future<List<NoteHit>> search(String q) async {
    final uri = Uri.parse(
      '${kBaseUrl}api/search?kind=note&limit=40&q=${Uri.encodeQueryComponent(q)}',
    );
    final r = await http
        .get(uri, headers: const {'Cache-Control': 'no-cache'})
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final d = jsonDecode(utf8.decode(r.bodyBytes));
    final rows = (d is Map ? d['results'] : null);
    if (rows is! List) throw Exception('搜索结果格式看不懂');
    return rows
        .whereType<Map<String, dynamic>>()
        .map(NoteHit.fromJson)
        .where((h) => h.id.isNotEmpty)
        .toList(growable: false);
  }
}

/// 手机版便笺：上面一张纸面卡（月份 + 最近七天 + 「写一张」+ 小花），
/// 下面是「最近」这份跨天的索引；点日期带里的某一天就只看那一天，
/// 点「看最近」回到全部。
class NotesPage extends StatefulWidget {
  const NotesPage({
    super.key,
    this.load,
    this.initialHit,
    this.dockClearance = 0,
  });

  final double dockClearance;

  /// A result selected from the native home’s full-text search.
  final NoteHit? initialHit;

  /// 默认走 [NotesApi.list]；测试里传一个假的，才能造出空态。
  final Future<List<NoteMeta>> Function()? load;

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  List<NoteMeta>? _notes;
  String? _error;

  /// 正在只看哪一天；null = 「最近」。
  String? _filterDay;

  /// 「最近」先给五张，剩下的点开再看，别一屏堆满。
  static const int _recentFold = 5;
  bool _showAll = false;

  /// 日期带一次铺开，一页一天，正中间那格就是「正在看的那天」。
  /// 基准放在中间（前后各五万天），往哪边都能一直划。
  static const int _stripBase = 50000;
  static const int _stripCount = 100001;
  late final PageController _stripCtl;

  /// 今天的零点；日期带以它为 0 往两边数。
  late final DateTime _today;

  /// 点箭头、点「今天」这种自己翻页的动作，中间经过的日子不算选中。
  bool _suppressStrip = false;

  /// 日期带正在拖、或者还在惯性滑：这段时间正文不做淡入，不然一天跳一次。
  bool _stripMoving = false;

  /// 上一次换日的方向：1 = 往后一天，-1 = 往前一天，0 = 跳过去（只淡入）。
  int _slideDir = 1;

  // ---- 搜索 ----

  final TextEditingController _searchCtl = TextEditingController();
  Timer? _debounce;
  int _seq = 0;
  bool _searching = false;
  bool _searchBusy = false;
  bool _searchOffline = false;
  String _query = '';
  List<NoteHit>? _hits;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    _stripCtl = PageController(
      initialPage: _stripBase,
      viewportFraction: 1 / 7,
    );
    _load();
    final hit = widget.initialHit;
    if (hit != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openHit(hit);
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _stripCtl.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  // ---- 日期带 ----

  /// 日期带第 [i] 格是哪一天。第 `_stripBase + 3` 格正好是今天。
  DateTime _dateOfIndex(int i) =>
      _today.add(Duration(days: i - _stripBase - 3));

  /// 翻到第 [k] 页时，正中间那格（也就是选中那天）是哪天。
  DateTime _dayOfPage(int k) => _today.add(Duration(days: k - _stripBase));

  int _pageOfDay(DateTime d) =>
      _stripBase + DateTime(d.year, d.month, d.day).difference(_today).inDays;

  /// 日期带停下时，正中间那格就是选中的那天。
  void _onStripPage(int page) {
    if (_suppressStrip) return;
    final key = _key(_dayOfPage(page));
    if (key == (_filterDay ?? _key(_today))) return;
    setState(() {
      _filterDay = key;
      _showAll = false;
      _slideDir = key.compareTo(_key(_today)) >= 0 ? 1 : -1;
    });
  }

  /// 把日期带翻到 [day]，顺手把它当成选中的那天。
  /// [instant] 给「点了搜索结果，先跳过去再开便笺」用，不播滑动动画。
  Future<void> _pick(DateTime day, {bool instant = false}) async {
    final d = DateTime(day.year, day.month, day.day);
    final key = _key(d);
    _hideSnack();
    if (!_stripCtl.hasClients) {
      // 刚从搜索态退回来，日期带还没挂上。
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    final page = _pageOfDay(d);
    if (_stripCtl.hasClients && _stripCtl.page?.round() != page) {
      if (instant) {
        _stripCtl.jumpToPage(page);
      } else {
        _suppressStrip = true;
        try {
          await _stripCtl.animateToPage(
            page,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          );
        } finally {
          _suppressStrip = false;
        }
        if (!mounted) return;
      }
    }
    if (!mounted || key == _filterDay) return;
    final dir = d.isAfter(DateTime.parse(_filterDay ?? _key(_today))) ? 1 : -1;
    setState(() {
      _filterDay = key;
      _showAll = false;
      _slideDir = dir;
    });
  }

  /// 回到「最近」，日期带滑回今天。
  void _backToRecent() {
    setState(() {
      _filterDay = null;
      _showAll = false;
      _slideDir = 0;
    });
    final page = _pageOfDay(_today);
    if (_stripCtl.hasClients && _stripCtl.page?.round() != page) {
      _suppressStrip = true;
      _stripCtl
          .animateToPage(
            page,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() => _suppressStrip = false);
    }
  }

  void _stepDay(int delta) {
    if (delta == 0) return;
    final from = DateTime.parse(_filterDay ?? _key(_today));
    _pick(from.add(Duration(days: delta)));
  }

  void _openSearch() {
    _hideSnack();
    setState(() {
      _searching = true;
      _query = '';
      _hits = null;
      _searchBusy = false;
      _searchOffline = false;
    });
  }

  void _closeSearch() {
    _debounce?.cancel();
    _searchCtl.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _searching = false;
      _query = '';
      _hits = null;
      _searchBusy = false;
      _searchOffline = false;
      _seq++; // 还在路上的结果作废
    });
  }

  void _onQuery(String raw) {
    final q = raw.trim();
    _debounce?.cancel();
    setState(() {
      _query = q;
      if (q.length < 2) {
        _hits = null;
        _searchBusy = false;
        _searchOffline = false;
        _seq++;
      }
    });
    if (q.length < 2) return;
    _debounce = Timer(const Duration(milliseconds: 260), () => _runSearch(q));
  }

  Future<void> _runSearch(String q) async {
    final mine = ++_seq;
    setState(() => _searchBusy = true);
    try {
      final hits = await NotesApi.search(q);
      if (!mounted || mine != _seq) return;
      setState(() {
        _hits = hits;
        _searchBusy = false;
        _searchOffline = false;
      });
    } catch (_) {
      if (!mounted || mine != _seq) return;
      // 电脑那边没连上：先拿手机上记下的标题和开头几行凑一下。
      final low = q.toLowerCase();
      final local = <NoteHit>[
        for (final x in _notes ?? const <NoteMeta>[])
          if (x.title.toLowerCase().contains(low) ||
              x.preview.toLowerCase().contains(low))
            NoteHit(
              id: x.id,
              title: x.displayTitle,
              date: x.date,
              snippet: x.preview,
            ),
      ];
      setState(() {
        _hits = local;
        _searchBusy = false;
        _searchOffline = true;
      });
    }
  }

  Future<void> _openHit(NoteHit h) async {
    _closeSearch();
    final d = DateTime.tryParse(h.date);
    if (d != null) await _pick(d, instant: true);
    await _openById(h.id);
  }

  static String _key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static const _weekNames = ['一', '二', '三', '四', '五', '六', '日'];

  Future<void> _load() async {
    try {
      final list = await (widget.load ?? NotesApi.list)();
      if (!mounted) return;
      setState(() {
        _notes = list;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  List<NoteMeta> get _allNotes => _notes ?? const <NoteMeta>[];

  /// 「最近」：跨天的一份，新的在前。
  List<NoteMeta> get _recentNotes {
    final rows = _allNotes.toList()
      ..sort((a, b) {
        final t = b.date.compareTo(a.date);
        return t != 0 ? t : b.time.compareTo(a.time);
      });
    return rows;
  }

  List<NoteMeta> get _dayNotes {
    final rows = _allNotes.where((n) => n.date == _filterDay).toList()
      ..sort((a, b) {
        final t = b.time.compareTo(a.time);
        return t != 0 ? t : b.mtime.compareTo(a.mtime);
      });
    return rows;
  }

  /// 日期带上这七天里有几天留下过字。
  int get _weekActive {
    var n = 0;
    for (var i = 0; i < 7; i++) {
      final d = _dateOfIndex(_stripBase + i);
      if (_allNotes.any((x) => x.date == _key(d))) n++;
    }
    return n;
  }

  int _countOn(String day) => _allNotes.where((n) => n.date == day).length;

  Future<void> _openById(String id) async {
    _hideSnack();
    try {
      final r = await http
          .get(
            Uri.parse(
              '${kBaseUrl}api/note/get?id=${Uri.encodeQueryComponent(id)}',
            ),
            headers: const {'Cache-Control': 'no-cache'},
          )
          .timeout(const Duration(seconds: 12));
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      final note = (d is Map ? d['note'] : null);
      if (note is! Map) throw Exception('这条便笺读不出来');
      final noteId = '${note['id'] ?? id}';
      final rev = (note['rev'] as num?)?.toInt();
      // 本机要是还留着一份没同步上去的底稿（rev 对得上才算数），认它。
      final draft = await NoteLocal.readDraft(
        NoteLocal.draftKey(noteId),
        rev: rev,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => NoteEditorPage(
            noteId: noteId,
            title: draft?['title'] ?? '${note['title'] ?? ''}',
            body: draft?['body'] ?? '${note['body'] ?? ''}',
            date: '${note['date'] ?? ''}',
            time: '${note['time'] ?? ''}',
            rev: rev,
            unsynced: draft != null,
          ),
        ),
      );
      await _load();
    } catch (e) {
      _toast('打不开：$e');
    }
  }

  Future<void> _create() async {
    _hideSnack();
    final now = DateTime.now();
    final day = _filterDay ?? _key(now);
    String two(int v) => v.toString().padLeft(2, '0');
    final time = day == _key(now)
        ? '${two(now.hour)}:${two(now.minute)}'
        : '00:00';
    final draft = await NoteLocal.readDraft('new', rev: null);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NoteEditorPage(
          date: day,
          time: time,
          title: draft?['title'] ?? '',
          body: draft?['body'] ?? '',
          unsynced: draft != null,
        ),
      ),
    );
    await _load();
  }

  /// 删一条便笺：先告诉服务器（它会挪进 .trash，名字还能拿回来），
  /// 成功再从本地列表里摘掉，并给一个「撤销」。
  Future<void> _delete(NoteMeta n) async {
    String trash = '';
    try {
      final r = await http
          .post(
            Uri.parse('${kBaseUrl}api/note/delete'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'id': n.id}),
          )
          .timeout(const Duration(seconds: 12));
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      if (r.statusCode != 200 || d is! Map || d['ok'] != true) {
        throw Exception('${d is Map ? d['error'] : 'HTTP ${r.statusCode}'}');
      }
      trash = (d['trash'] as String?) ?? '';
    } catch (e) {
      _toast('没删掉：$e');
      return;
    }
    if (!mounted) return;
    setState(() {
      _notes = _allNotes.where((x) => x.id != n.id).toList(growable: false);
    });
    // 这条要是还在本机留着没同步上去的底稿，一并清掉，免得下次又开成草稿。
    try {
      await NoteLocal.clearDraft(NoteLocal.draftKey(n.id));
    } catch (_) {}
    _undoToast('已删掉「${n.displayTitle}」', trash);
  }

  void _undoToast(String msg, String trash) {
    _snack(
      msg,
      trash.isEmpty
          ? null
          : SnackBarAction(label: '撤销', onPressed: () => _restore(trash)),
    );
  }

  Future<void> _restore(String trash) async {
    try {
      await http
          .post(
            Uri.parse('${kBaseUrl}api/note/restore'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'trash': trash}),
          )
          .timeout(const Duration(seconds: 12));
    } catch (_) {}
    await _load();
  }

  void _toast(String msg) => _snack(msg, null);

  /// 提醒消息的统一出口。
  ///
  /// `persist: false` 必须显式写：这版 Flutter 里 `SnackBar.persist`
  /// 默认就等于「有没有 action」（snack_bar.dart 构造里 `persist ??= action != null`），
  /// 于是带「撤销」按钮的提醒会一直挂在底下不消失 —— 就是这次看到的样子。
  void _snack(String msg, SnackBarAction? action) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(fontSize: 13)),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
          persist: false,
          action: action,
        ),
      );
  }

  void _hideSnack() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
  }

  @override
  Widget build(BuildContext context) {
    final skin = HomeSkin.of(context);
    final n = NoteInk.of(skin.isDark);
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) _closeSearch();
      },
      child: Container(
        color: n.bg,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 14, 0),
                child: _searching ? _searchHead(n) : _pageHead(n),
              ),
              if (!_searching)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: _sheet(n),
                ),
              Expanded(
                child: AnimatedSwitcher(
                  // 手指还在带子上滑的时候不播切换动画，不然一天跳一下。
                  duration: _stripMoving
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  // ListView 在 Stack 里得有确定的高度，不然约束是无界的。
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [...previous, ?current],
                  ),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: Offset(_slideDir * 0.035, 0),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(_searching ? '搜' : (_filterDay ?? '最近')),
                    child: _searching ? _searchBody(n) : _body(n),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---- 页头 ----

  Widget _pageHead(NoteInk n) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'NOTES',
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1,
                  letterSpacing: 1.7,
                  fontWeight: FontWeight.w600,
                  color: n.muted,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '便签',
                style: TextStyle(
                  fontSize: 26,
                  height: 1.1,
                  letterSpacing: -0.4,
                  fontWeight: FontWeight.w700,
                  color: n.ink,
                ),
              ),
            ],
          ),
        ),
        _headButton(Icons.search_rounded, '搜便笺', _openSearch, n),
        const SizedBox(width: 2),
        _headButton(Icons.add_rounded, '写一张', _create, n),
      ],
    );
  }

  Widget _headButton(IconData icon, String tip, VoidCallback onTap, NoteInk n) {
    return Semantics(
      label: tip,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(child: Icon(icon, size: 20, color: n.ink)),
        ),
      ),
    );
  }

  Widget _searchHead(NoteInk n) {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          GestureDetector(
            onTap: _closeSearch,
            behavior: HitTestBehavior.opaque,
            child: SizedBox(
              width: 40,
              height: 44,
              child: Center(
                child: Icon(Icons.arrow_back_ios_new, size: 15, color: n.ink),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: n.paper,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: n.rule),
              ),
              child: Row(
                children: [
                  Icon(Icons.search, size: 16, color: n.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _searchCtl,
                      autofocus: true,
                      onChanged: _onQuery,
                      onSubmitted: (v) {
                        _debounce?.cancel();
                        final q = v.trim();
                        if (q.length >= 2) _runSearch(q);
                      },
                      textInputAction: TextInputAction.search,
                      cursorColor: n.accent,
                      cursorWidth: 1.4,
                      style: TextStyle(fontSize: 14, color: n.ink),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                        hintText: '搜便笺里的字…',
                        hintStyle: TextStyle(fontSize: 13.5, color: n.muted),
                      ),
                    ),
                  ),
                  if (_searchBusy)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.6,
                          color: n.muted,
                        ),
                      ),
                    ),
                  if (_query.isNotEmpty)
                    GestureDetector(
                      onTap: () {
                        _searchCtl.clear();
                        _onQuery('');
                      },
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          '清空',
                          style: TextStyle(fontSize: 11.5, color: n.muted),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- 顶部纸面卡 ----

  /// 极浅的弥散投影：只在卡片底部“托”一层，不做厚重悬浮感。
  static List<BoxShadow> _cardShadow(NoteInk n) => [
    BoxShadow(
      color: n.ink.withValues(alpha: 0.045),
      blurRadius: 20,
      offset: const Offset(0, 8),
    ),
    BoxShadow(
      color: n.ink.withValues(alpha: 0.02),
      blurRadius: 3,
      offset: const Offset(0, 1),
    ),
  ];

  Widget _sheet(NoteInk n) {
    return Container(
      decoration: BoxDecoration(
        color: n.paper,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: n.rule),
        boxShadow: _cardShadow(n),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '${DateTime.now().month}月',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1,
                    fontWeight: FontWeight.w600,
                    color: n.ink,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '这几天',
                  style: TextStyle(fontSize: 11.5, height: 1, color: n.muted),
                ),
                const Spacer(),
                Text(
                  '$_weekActive 天有落笔',
                  style: TextStyle(fontSize: 11.5, height: 1, color: n.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _strip(n),
          _sheetFoot(n),
        ],
      ),
    );
  }

  /// 日期带：一页一天，能连着往前/往后滑，甩一下能一口气划过好多天；
  /// 停下时正中间那格就是选中的那天。卡片的其它地方不接手势。
  Widget _strip(NoteInk n) {
    return SizedBox(
      height: 50,
      child: LayoutBuilder(
        builder: (context, box) {
          // 一格取整像素：七格宽度刚好是整数，滑到哪都对齐，也躲开
          // PageView 在超长列表上的浮点精度断言（39.4285… × 十万页）。
          final cell = ((box.maxWidth - 12) / 7).floorToDouble();
          if (cell <= 0) return const SizedBox.shrink();
          return Center(
            child: SizedBox(
              width: cell * 7,
              child: NotificationListener<ScrollNotification>(
                onNotification: (nt) {
                  if (nt is ScrollStartNotification && !_stripMoving) {
                    setState(() => _stripMoving = true);
                  } else if (nt is ScrollEndNotification && _stripMoving) {
                    setState(() => _stripMoving = false);
                  }
                  return false;
                },
                child: PageView.builder(
                  key: const ValueKey('note-head'),
                  controller: _stripCtl,
                  padEnds: false,
                  scrollDirection: Axis.horizontal,
                  physics: _StripPhysics(cell: cell),
                  itemCount: _stripCount,
                  onPageChanged: _onStripPage,
                  itemBuilder: (context, i) => _dayCell(n, _dateOfIndex(i)),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _dayCell(NoteInk n, DateTime d) {
    final key = _key(d);
    final count = _countOn(key);
    final on = key == _filterDay;
    final isToday = key == _key(_today);
    final color = on ? Colors.white : n.ink;
    return GestureDetector(
      onTap: () => _pick(d),
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            _weekNames[d.weekday - 1],
            style: TextStyle(
              fontSize: 11,
              height: 1,
              color: on ? n.accent : n.muted,
              fontWeight: on ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
          const SizedBox(height: 5),
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? n.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              border: !on && isToday
                  ? Border.all(color: n.accent.withValues(alpha: 0.3))
                  : null,
            ),
            child: Text(
              '${d.day}',
              style: TextStyle(
                fontSize: 15,
                height: 1,
                fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                color: color,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Container(
            width: 3,
            height: 3,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: count > 0
                  ? (on ? n.accent : n.accent.withValues(alpha: 0.55))
                  : Colors.transparent,
            ),
          ),
        ],
      ),
    );
  }

  /// 卡片底：左边「写一张」，右边小花伏案；图底用渐变淡出，不出现白框。
  Widget _sheetFoot(NoteInk n) {
    return SizedBox(
      height: 108,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            left: 16,
            bottom: 18,
            child: GestureDetector(
              onTap: _create,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '写一张',
                      style: TextStyle(
                        fontSize: 15,
                        height: 1,
                        fontWeight: FontWeight.w600,
                        color: n.accent,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 17,
                      color: n.accent,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            right: 6,
            bottom: 0,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black, Colors.black, Colors.transparent],
                stops: [0, 0.66, 1],
              ).createShader(r),
              child: Image.asset(
                'assets/art/hana-project.webp',
                height: 104,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- 正文 ----

  Widget _body(NoteInk n) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            '读不到便笺：$_error',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.6, color: n.muted),
          ),
        ),
      );
    }
    if (_notes == null) {
      return Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2, color: n.accent),
        ),
      );
    }

    final filtered = _filterDay != null;
    final rows = filtered ? _dayNotes : _recentNotes;
    if (rows.isEmpty) return _empty(n);

    final fold = !filtered && !_showAll && rows.length > _recentFold;
    final shown = fold ? rows.take(_recentFold).toList() : rows;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 12, 2),
          child: _sectionHead(n, rows),
        ),
        Expanded(
          child: RefreshIndicator(
            color: n.accent,
            onRefresh: _load,
            child: NotificationListener<ScrollNotification>(
              // 一滚动就把「已删掉 …」收掉，别让它一直压在列表底下。
              onNotification: (_) {
                _hideSnack();
                return false;
              },
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  10 + widget.dockClearance,
                ),
                physics: const AlwaysScrollableScrollPhysics(),
                child: _listCard(n, shown, rows.length, filtered),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 列表卡片：高度跟着内容走，便笺少时不会拉出一大片空白纸面。
  Widget _listCard(NoteInk n, List<NoteMeta> shown, int total, bool filtered) {
    Widget snap(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: child,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: n.paper,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: n.rule),
        boxShadow: _cardShadow(n),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Column(
          children: [
            for (var i = 0; i < shown.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  thickness: 1,
                  color: n.rule.withValues(alpha: 0.85),
                  indent: filtered ? 16 : 72,
                  endIndent: 16,
                ),
              snap(
                _SwipeToDelete(
                  ink: n,
                  background: n.paper,
                  onDelete: () => _delete(shown[i]),
                  child: _Row(
                    note: shown[i],
                    ink: n,
                    showDate: !filtered,
                    onTap: () => _openById(shown[i].id),
                  ),
                ),
              ),
            ],
            if (total > shown.length)
              snap(_listFoot(n, total - shown.length))
            else
              const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Widget _sectionHead(NoteInk n, List<NoteMeta> rows) {
    if (_filterDay == null) {
      final months = rows.map((r) => r.date).where((d) => d.isNotEmpty).toList()
        ..sort();
      final range = months.isEmpty
          ? ''
          : months.first == months.last
          ? _md(months.first)
          : '${_md(months.first)} — ${_md(months.last)}';
      return Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            '最近',
            style: TextStyle(
              fontSize: 13,
              height: 1,
              fontWeight: FontWeight.w600,
              color: n.ink,
            ),
          ),
          const Spacer(),
          // 区间放到右端，跟设计稿一样靠边、不跟标题挤在一起。
          Flexible(
            flex: 0,
            child: Text(
              range,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, height: 1, color: n.muted),
            ),
          ),
        ],
      );
    }

    final d = DateTime.parse(_filterDay!);
    return Row(
      children: [
        GestureDetector(
          onTap: () => _stepDay(-1),
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Center(
              child: Icon(Icons.chevron_left, size: 20, color: n.muted),
            ),
          ),
        ),
        Text(
          '${d.month}月${d.day}日',
          style: TextStyle(
            fontSize: 13,
            height: 1,
            fontWeight: FontWeight.w600,
            color: n.ink,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '周${_weekNames[d.weekday - 1]} · ${rows.length} 条',
          style: TextStyle(fontSize: 11.5, height: 1, color: n.muted),
        ),
        GestureDetector(
          onTap: () => _stepDay(1),
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Center(
              child: Icon(Icons.chevron_right, size: 20, color: n.muted),
            ),
          ),
        ),
        const Spacer(),
        GestureDetector(
          onTap: _backToRecent,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Text(
              '看最近',
              style: TextStyle(
                fontSize: 12,
                height: 1,
                fontWeight: FontWeight.w600,
                color: n.accent,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _listFoot(NoteInk n, int rest) {
    if (rest <= 0) return const SizedBox(height: 8);
    return GestureDetector(
      onTap: () => setState(() => _showAll = true),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
        child: Row(
          children: [
            Text(
              '还有 $rest 张',
              style: TextStyle(fontSize: 11.5, color: n.muted),
            ),
            const SizedBox(width: 6),
            Text(
              '展开全部',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: n.accent,
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 15, color: n.accent),
          ],
        ),
      ),
    );
  }

  Widget _empty(NoteInk n) {
    final filtered = _filterDay != null;
    final d = DateTime.parse(_filterDay ?? _key(_today));
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 8, 32, 60),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/art/note.png',
              width: 60,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
              opacity: const AlwaysStoppedAnimation(0.9),
            ),
            const SizedBox(height: 14),
            Text(
              filtered ? '${d.month}月${d.day}日，还没有留下便笺。' : '还没有便笺。',
              style: TextStyle(fontSize: 12.5, height: 1.6, color: n.muted),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: _create,
              behavior: HitTestBehavior.opaque,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: n.rule),
                ),
                child: Text(
                  filtered ? '在这一天写一条' : '写一张',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: n.accent,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchBody(NoteInk n) {
    if (_query.length < 2) {
      return _hint(n, '输入两个字以上开始搜。\n标题、正文里的字都能找着。');
    }
    final hits = _hits;
    if (hits == null) {
      if (_searchBusy) {
        return Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2, color: n.accent),
          ),
        );
      }
      return _hint(n, '输入两个字以上开始搜。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 16, 4),
          child: Row(
            children: [
              Text(
                '${hits.length} 条',
                style: TextStyle(fontSize: 11.5, color: n.muted),
              ),
              if (_searchOffline) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '没连上电脑，只搜了本机记下的标题和开头',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: n.muted),
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: hits.isEmpty
              ? _hint(n, '没有提到「$_query」的便笺。')
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    2,
                    16,
                    90 + widget.dockClearance,
                  ),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: hits.length,
                  separatorBuilder: (_, i) => Divider(
                    height: 1,
                    thickness: 1,
                    color: n.rule.withValues(alpha: 0.85),
                  ),
                  itemBuilder: (context, i) => _HitRow(
                    hit: hits[i],
                    ink: n,
                    onTap: () => _openHit(hits[i]),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _hint(NoteInk n, String text) => Center(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(28, 10, 28, 60),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12.5, height: 1.7, color: n.muted),
      ),
    ),
  );
}

/// 日期带的手感：手指拖着能连着走；松手按甩出去的速度滑一段，
/// 最后吸到最近的一格，不会停在两格中间。
class _StripPhysics extends ScrollPhysics {
  const _StripPhysics({required this.cell, super.parent});

  /// 一格多宽（逻辑像素）。
  final double cell;

  static final SpringDescription _spring = SpringDescription.withDampingRatio(
    mass: 0.55,
    stiffness: 130,
    ratio: 1.0,
  );

  @override
  _StripPhysics applyTo(ScrollPhysics? ancestor) =>
      _StripPhysics(cell: cell, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final tol = toleranceFor(position);
    if (velocity.abs() < tol.velocity &&
        position.pixels == position.maxScrollExtent) {
      return null;
    }
    // 甩得越快，滑得越远：速度换算成一段距离再加到落点上，然后吸到整格。
    final projected = position.pixels + velocity * 0.28;
    var target = (projected / cell).roundToDouble() * cell;
    target = target.clamp(position.minScrollExtent, position.maxScrollExtent);
    if (velocity.abs() < tol.velocity &&
        (position.pixels - target).abs() < 0.5) {
      return null;
    }
    return ScrollSpringSimulation(
      _spring,
      position.pixels,
      target,
      velocity,
      tolerance: tol,
    );
  }
}

/// 搜索结果的一行：标题 + 那天 + 命中片段（片段里带 `[[ ]]` 标记）。
class _HitRow extends StatelessWidget {
  const _HitRow({required this.hit, required this.ink, required this.onTap});

  final NoteHit hit;
  final NoteInk ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = ink;
    final snippet = hit.snippet.trim();
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 13, 0, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    hit.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: n.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  _md(hit.date),
                  style: TextStyle(fontSize: 11, color: n.muted),
                ),
              ],
            ),
            if (snippet.isNotEmpty) ...[
              const SizedBox(height: 5),
              _MarkedText(text: snippet, ink: n),
            ],
          ],
        ),
      ),
    );
  }
}

/// `2026-11-27` → `11月27日`。
String _md(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${d.month}月${d.day}日';
}

/// 把服务器用 `[[` `]]` 圈出的命中段加上底色，其余照排。
class _MarkedText extends StatelessWidget {
  const _MarkedText({required this.text, required this.ink});

  final String text;
  final NoteInk ink;

  @override
  Widget build(BuildContext context) {
    final n = ink;
    final spans = <TextSpan>[];
    var rest = text.replaceAll('\n', ' ');
    while (rest.isNotEmpty) {
      final a = rest.indexOf('[[');
      final b = a < 0 ? -1 : rest.indexOf(']]', a + 2);
      if (a < 0 || b < 0) {
        spans.add(TextSpan(text: rest));
        break;
      }
      if (a > 0) spans.add(TextSpan(text: rest.substring(0, a)));
      spans.add(
        TextSpan(
          text: rest.substring(a + 2, b),
          style: TextStyle(
            color: n.ink,
            fontWeight: FontWeight.w600,
            backgroundColor: n.accent.withValues(alpha: 0.12),
          ),
        ),
      );
      rest = rest.substring(b + 2);
    }
    return Text.rich(
      TextSpan(
        style: TextStyle(fontSize: 12.5, height: 1.55, color: n.muted),
        children: spans,
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// 列表的一行：左边日期块（最近）/ 时间（单日），右边标题 + 一行开头。
class _Row extends StatelessWidget {
  const _Row({
    required this.note,
    required this.ink,
    required this.onTap,
    required this.showDate,
  });

  final NoteMeta note;
  final NoteInk ink;
  final bool showDate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = ink;
    final d = DateTime.tryParse(note.date);
    final raw = note.displayPreview;
    final preview = raw.isEmpty ? '纯文本 · 打开后显示全文' : raw;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: EdgeInsets.fromLTRB(0, showDate ? 14 : 13, 0, 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 44,
              child: showDate && d != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${d.day}',
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.1,
                            fontWeight: FontWeight.w600,
                            color: n.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '周${_NotesPageState._weekNames[d.weekday - 1]}',
                          style: TextStyle(
                            fontSize: 10,
                            height: 1,
                            color: n.muted,
                          ),
                        ),
                      ],
                    )
                  : Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        note.time,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.2,
                          color: n.muted,
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          note.displayTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.2,
                            fontWeight: FontWeight.w600,
                            color: n.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        showDate ? note.time : '${note.chars} 字',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.2,
                          color: n.muted,
                        ),
                      ),
                    ],
                  ),
                  if (preview.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      preview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.62,
                        color: n.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 左滑露出「删除」键的列表行。
///
/// 没接第三方滑动库：只要横向拖、松手吸附到「露出 72px」或「盖回去」两种状态，
/// 拖的时候跟手，松手用 160ms 收。露出来的时候点别处会盖回去，不会误开便笺。
class _SwipeToDelete extends StatefulWidget {
  const _SwipeToDelete({
    required this.ink,
    required this.background,
    required this.onDelete,
    required this.child,
  });

  final NoteInk ink;
  final Color background;
  final Future<void> Function() onDelete;
  final Widget child;

  @override
  State<_SwipeToDelete> createState() => _SwipeToDeleteState();
}

class _SwipeToDeleteState extends State<_SwipeToDelete> {
  /// 删除键露出来的宽度。
  static const double _reveal = 72;

  double _dx = 0;
  bool _dragging = false;
  bool _busy = false;

  bool get _open => _dx != 0;

  void _settle(double target) {
    setState(() {
      _dragging = false;
      _dx = target;
    });
  }

  Future<void> _fire() async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.onDelete();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _dx = 0;
      _dragging = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth.isFinite ? box.maxWidth : 1.0;
        return Stack(
          children: [
            Positioned.fill(
              child: Align(
                alignment: Alignment.centerRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _busy ? null : _fire,
                  child: Container(
                    width: _reveal,
                    decoration: BoxDecoration(
                      color: const Color(0xFFB4432F),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.6,
                              color: Colors.white,
                            ),
                          )
                        : const Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: Colors.white,
                              ),
                              SizedBox(height: 2),
                              Text(
                                '删除',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
            AnimatedSlide(
              offset: Offset(w == 0 ? 0 : _dx / w, 0),
              duration: _dragging
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              child: GestureDetector(
                // 只认横向拖，纵向留给列表滚动。
                onHorizontalDragStart: (_) => setState(() => _dragging = true),
                onHorizontalDragUpdate: (d) => setState(() {
                  _dragging = true;
                  _dx = (_dx + d.delta.dx).clamp(-_reveal, 0).toDouble();
                }),
                onHorizontalDragEnd: (_) =>
                    _settle(_dx < -_reveal / 2 ? -_reveal : 0),
                onHorizontalDragCancel: () =>
                    _settle(_dx < -_reveal / 2 ? -_reveal : 0),
                // 前景必须不透，否则右边 72px 的红色底一直露在行尾。
                child: ColoredBox(
                  color: widget.background,
                  child: widget.child,
                ),
              ),
            ),
            if (_open)
              // 盖回区域：点一下收起，不穿过到便笺本身；右边 72px 留给删除键。
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                right: _reveal,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _settle(0),
                  child: const SizedBox.shrink(),
                ),
              ),
          ],
        );
      },
    );
  }
}
