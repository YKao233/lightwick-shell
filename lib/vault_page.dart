import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'external_open.dart';
import 'note_ink.dart';
import 'pdf_page.dart';
import 'theme.dart';
import 'vault_doc_page.dart';
import 'viewer_page.dart';

/// 收藏夹：和网页版对齐的原生实现。
///
/// 对齐的东西：归档 / 还原、打标签（同一份 vault_tags.json）、删除、复制路径、
/// 加入收藏夹、归档箱切换、按类别筛选、搜索，以及 .md 笔记的渲染阅读。
class VaultPage extends StatefulWidget {
  const VaultPage({
    super.key,
    this.refreshRevision = 0,
    this.dockClearance = 0,
    this.load,
    this.thumb,
  });

  final double dockClearance;

  final int refreshRevision;

  /// 测试与预览可以塞一份自己的数据，正式运行时走 [HandApi.fetchVault]。
  final Future<List<VaultItem>> Function(String scope)? load;

  /// 缩略图来源，默认是服务端裁好的图；离屏渲染时换成本地文件。
  final ImageProvider Function(VaultItem item)? thumb;

  @override
  State<VaultPage> createState() => _VaultPageState();
}

class _VaultPageState extends State<VaultPage> {
  final _api = HandApi();
  List<VaultItem>? _items;
  String? _error;

  /// main = 收藏夹，archive = 归档箱。
  String _scope = 'main';
  bool _busy = false;
  bool _uploading = false;
  int _loadGeneration = 0;

  final _search = TextEditingController();
  String _q = '';
  String _kind = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(VaultPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshRevision != oldWidget.refreshRevision) _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    try {
      final list = widget.load == null
          ? await _api.fetchVault(scope: _scope)
          : await widget.load!(_scope);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _items = list;
        _error = null;
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() => _error = '$e');
    }
  }

  Future<void> _switchScope(String scope) async {
    if (_scope == scope) return;
    setState(() {
      _scope = scope;
      _items = null;
      _error = null;
    });
    await _load();
  }

  List<VaultItem> get _visible {
    final all = _items ?? const <VaultItem>[];
    return all
        .where((it) {
          if (_kind != 'all' && it.kind != _kind) return false;
          if (_q.isEmpty) return true;
          final q = _q.toLowerCase();
          return it.name.toLowerCase().contains(q) ||
              it.tags.any((t) => t.toLowerCase().contains(q));
        })
        .toList(growable: false);
  }

  // ── 动作 ──────────────────────────────────────────────

  Future<void> _addFiles() async {
    if (_uploading) return;
    FilePickerResult? res;
    try {
      res = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        withData: true,
      );
    } catch (e) {
      if (!mounted) return;
      _toast('打不开选文件的面板：$e');
      return;
    }
    if (res == null || res.files.isEmpty) return;

    setState(() => _uploading = true);
    var ok = 0;
    String? lastError;
    for (final f in res.files) {
      final bytes = f.bytes;
      if (bytes == null) {
        lastError = '${f.name} 读不出来';
        continue;
      }
      try {
        await _api.uploadVault(f.name, bytes);
        ok++;
      } catch (e) {
        lastError = '${f.name}：$e';
      }
    }
    if (!mounted) return;
    setState(() => _uploading = false);
    await _load();
    if (!mounted) return;
    if (ok > 0) {
      _toast(lastError == null ? '加进来 $ok 个文件' : '加进来 $ok 个，有一个没成：$lastError');
    } else {
      _toast('一个都没传上去：${lastError ?? '未知原因'}');
    }
  }

  Future<void> _toggleArchive(VaultItem it) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _api.vaultArchive(it.name, !it.isArchived);
      await _load();
      if (!mounted) return;
      _toast(it.isArchived ? '已还原到收藏夹' : '已归档');
    } catch (e) {
      if (!mounted) return;
      _toast('没成功：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyPath(VaultItem it) async {
    final text = it.path.isNotEmpty ? it.path : it.name;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _toast(text.length > 40 ? '路径已复制' : '已复制：$text');
  }

  Future<void> _delete(VaultItem it) async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final skin = HomeSkin.of(ctx);
        final t = Tokens.of(ctx);
        return AlertDialog(
          backgroundColor: skin.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(R.lg),
            side: BorderSide(color: skin.line),
          ),
          title: Text(
            '永久删除这个文件？',
            style: sansStyle(
              t,
              size: 16,
              weight: FontWeight.w600,
              color: skin.ink,
            ),
          ),
          content: Text(
            '${it.name}\n\n直接删掉硬盘上的文件，不进回收站，也恢复不了。',
            style: sansStyle(t, size: 13, color: skin.muted, height: 1.65),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                '算了',
                style: sansStyle(t, size: 13.5, color: skin.muted),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(
                '删除',
                style: sansStyle(
                  t,
                  size: 13.5,
                  weight: FontWeight.w600,
                  color: const Color(0xFFC0563F),
                ),
              ),
            ),
          ],
        );
      },
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _api.vaultDelete(it.name, scope: it.scope);
      await _load();
      if (!mounted) return;
      _toast('已删除');
    } catch (e) {
      if (!mounted) return;
      _toast('没删掉：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editTags(VaultItem it) async {
    final pool = <String>{};
    for (final row in _items ?? const <VaultItem>[]) {
      pool.addAll(row.tags);
    }
    final picked = <String>{...it.tags};
    final ctrl = TextEditingController();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final skin = HomeSkin.of(ctx);
        final t = Tokens.of(ctx);
        return StatefulBuilder(
          builder: (ctx2, setSheet) {
            Widget chip(String label, bool on, VoidCallback tap) =>
                GestureDetector(
                  onTap: tap,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: on ? skin.purple : Colors.transparent,
                      border: Border.all(color: on ? skin.purple : skin.line),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      label,
                      style: sansStyle(
                        t,
                        size: 12.5,
                        weight: on ? FontWeight.w600 : FontWeight.w400,
                        color: on ? Colors.white : skin.ink,
                      ),
                    ),
                  ),
                );

            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx2).viewInsets.bottom,
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: skin.card,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(R.xl),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '给这个文件打标签',
                      style: sansStyle(
                        t,
                        size: 16,
                        weight: FontWeight.w600,
                        color: skin.ink,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '点一下已有标签，或者在下面新建一个',
                      style: sansStyle(t, size: 12, color: skin.muted),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 9,
                      runSpacing: 9,
                      children: [
                        for (final tag in pool.toList()..sort())
                          chip(tag, picked.contains(tag), () {
                            setSheet(() {
                              if (picked.contains(tag)) {
                                picked.remove(tag);
                              } else {
                                picked.add(tag);
                              }
                            });
                          }),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            height: 42,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              border: Border.all(color: skin.line),
                              borderRadius: BorderRadius.circular(R.md),
                            ),
                            child: TextField(
                              controller: ctrl,
                              maxLength: 16,
                              cursorColor: skin.purple,
                              style: sansStyle(t, size: 13.5, color: skin.ink),
                              decoration: InputDecoration(
                                counterText: '',
                                isDense: true,
                                border: InputBorder.none,
                                hintText: '新标签，比如「参考」',
                                hintStyle: sansStyle(
                                  t,
                                  size: 13,
                                  color: skin.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 42,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: skin.purpleSoft,
                              foregroundColor: skin.purpleInk,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(R.md),
                              ),
                            ),
                            onPressed: () {
                              final v = ctrl.text.trim();
                              if (v.isEmpty) return;
                              setSheet(() => picked.add(v));
                              ctrl.clear();
                            },
                            child: Text(
                              '加上',
                              style: sansStyle(
                                t,
                                size: 13,
                                color: skin.purpleInk,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: skin.line),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(R.md),
                              ),
                              minimumSize: const Size.fromHeight(44),
                            ),
                            onPressed: () => Navigator.of(ctx2).pop(false),
                            child: Text(
                              '取消',
                              style: sansStyle(
                                t,
                                size: 13.5,
                                color: skin.muted,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: skin.rose,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(R.md),
                              ),
                              minimumSize: const Size.fromHeight(44),
                            ),
                            onPressed: () => Navigator.of(ctx2).pop(true),
                            child: Text(
                              '保存',
                              style: sansStyle(
                                t,
                                size: 13.5,
                                weight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (saved != true) return;
    try {
      await _api.vaultSetTags(it.name, picked.toList());
      await _load();
      if (!mounted) return;
      _toast('标签已保存');
    } catch (e) {
      if (!mounted) return;
      _toast('没保存上：$e');
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(fontSize: 13)),
          duration: const Duration(milliseconds: 1900),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _open(VaultItem it) async {
    if (it.isMarkdown) {
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => VaultDocPage(name: it.name)));
      return;
    }
    // PDF 交给壳自己渲染：WebView 不认 PDF，交出去只剩白屏。
    if (it.ext.toLowerCase() == 'pdf') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PdfPage(
            title: it.name,
            url: it.fileUrl,
            headers: {
              if (kPanelKey.isNotEmpty) 'Cookie': 'harness_panel=$kPanelKey',
            },
          ),
        ),
      );
      return;
    }
    // office 文档不在壳里渲染，交给 WPS / Office：见 external_open.dart 里的理由。
    if (wantsExternalOpen(it.ext)) {
      _toast('正在取文件…');
      final r = await openWithExternalApp(
        url: it.fileUrl,
        fileName: it.name,
        headers: {
          if (kPanelKey.isNotEmpty) 'Cookie': 'harness_panel=$kPanelKey',
        },
      );
      if (!mounted) return;
      if (!r.ok) _toast(r.message);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ViewerPage(title: it.name, url: it.fileUrl),
      ),
    );
  }

  // ── 界面 ──────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final n = NoteInk.of(Theme.of(context).brightness == Brightness.dark);
    final t = Tokens.of(context);

    return ColoredBox(
      color: n.bg,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: _pageHead(n, t),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: _scopes(n, t),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _sheet(n, t),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: _body(n, t),
              ),
            ),
          ],
        ),
      ),
    );
  }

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

  String _bytes(int size) {
    if (size <= 0) return '';
    if (size < 1024) return '$size B';
    final kb = size / 1024;
    if (kb < 1024) return '${kb.round()} KB';
    return '${(kb / 1024).toStringAsFixed(1)} MB';
  }

  Widget _pageHead(NoteInk n, Tokens t) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'VAULT',
                style: sansStyle(
                  t,
                  size: 10.5,
                  letterSpacing: 1.7,
                  weight: FontWeight.w600,
                  color: n.muted,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                _scope == 'main' ? '收藏' : '归档箱',
                style: sansStyle(
                  t,
                  size: 26,
                  letterSpacing: -0.4,
                  weight: FontWeight.w700,
                  color: n.ink,
                ),
              ),
            ],
          ),
        ),
        _addButton(n, t),
      ],
    );
  }

  Widget _addButton(NoteInk n, Tokens t) {
    return Semantics(
      button: true,
      label: '加入资料',
      child: GestureDetector(
        onTap: _uploading ? null : _addFiles,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: n.accent.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: n.accent.withValues(alpha: 0.22)),
          ),
          child: _uploading
              ? SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: n.accent,
                  ),
                )
              : Icon(Icons.add_rounded, size: 22, color: n.accent),
        ),
      ),
    );
  }

  Widget _scopes(NoteInk n, Tokens t) {
    return Row(
      children: [
        _scopeTab(n, t, '收藏', 'main'),
        const SizedBox(width: 18),
        _scopeTab(n, t, '归档箱', 'archive'),
      ],
    );
  }

  Widget _scopeTab(NoteInk n, Tokens t, String label, String scope) {
    final on = _scope == scope;
    return GestureDetector(
      onTap: () => _switchScope(scope),
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: on ? n.accent : Colors.transparent,
              width: 1.5,
            ),
          ),
        ),
        child: Text(
          label,
          style: sansStyle(
            t,
            size: 13.5,
            weight: on ? FontWeight.w600 : FontWeight.w400,
            color: on ? n.ink : n.muted,
          ),
        ),
      ),
    );
  }

  Widget _sheet(NoteInk n, Tokens t) {
    final all = _items ?? const <VaultItem>[];
    final shown = _visible;
    final total = shown.fold<int>(0, (sum, it) => sum + it.size);

    return Container(
      decoration: BoxDecoration(
        color: n.paper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: n.rule),
        boxShadow: _cardShadow(n),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 0),
            child: Row(
              children: [
                Text(
                  '${shown.length} 个资料',
                  style: sansStyle(
                    t,
                    size: 13,
                    weight: FontWeight.w600,
                    color: n.ink,
                  ),
                ),
                if (total > 0) ...[
                  const SizedBox(width: 6),
                  Text(
                    '· ${_bytes(total)}',
                    style: sansStyle(t, size: 11.5, color: n.muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 44,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(children: _chips(n, t, all)),
            ),
          ),
          _searchRow(n, t),
        ],
      ),
    );
  }

  List<Widget> _chips(NoteInk n, Tokens t, List<VaultItem> all) {
    const order = ['doc', 'video', 'image', 'audio'];
    const names = {'doc': '文档', 'video': '视频', 'image': '图片', 'audio': '音频'};
    final counts = <String, int>{};
    for (final it in all) {
      counts[it.kind] = (counts[it.kind] ?? 0) + 1;
    }
    return [
      _chip(n, t, '全部', 'all', all.length),
      for (final k in order)
        if ((counts[k] ?? 0) > 0) _chip(n, t, names[k]!, k, counts[k]!),
      for (final e in counts.entries)
        if (!order.contains(e.key) && e.key.isNotEmpty)
          _chip(n, t, e.key.toUpperCase(), e.key, e.value),
    ];
  }

  Widget _chip(NoteInk n, Tokens t, String label, String kind, int count) {
    final on = _kind == kind;
    return GestureDetector(
      onTap: () => setState(() => _kind = kind),
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: on ? n.accent : Colors.transparent,
              width: 1.5,
            ),
          ),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: sansStyle(
                t,
                size: 12.5,
                weight: on ? FontWeight.w600 : FontWeight.w400,
                color: on ? n.ink : n.muted,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              '$count',
              style: sansStyle(
                t,
                size: 10.5,
                color: on ? n.accent : n.muted.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchRow(NoteInk n, Tokens t) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: n.rule)),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 17, color: n.muted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _search,
              onChanged: (v) => setState(() => _q = v.trim()),
              cursorColor: n.accent,
              style: sansStyle(t, size: 13, color: n.ink),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: '搜文件名或标签',
                hintStyle: sansStyle(t, size: 13, color: n.muted),
              ),
            ),
          ),
          if (_q.isNotEmpty)
            GestureDetector(
              onTap: () => setState(() {
                _search.clear();
                _q = '';
              }),
              behavior: HitTestBehavior.opaque,
              child: SizedBox(
                width: 36,
                height: 36,
                child: Icon(Icons.close_rounded, size: 16, color: n.muted),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card(NoteInk n, {required Widget child}) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: n.paper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: n.rule),
      ),
      child: child,
    );
  }

  Widget _body(NoteInk n, Tokens t) {
    if (_error != null) {
      return _card(
        n,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Text(
            '拉不到收藏夹：$_error',
            style: sansStyle(t, size: 13, color: const Color(0xFFB4523F)),
          ),
        ),
      );
    }
    if (_items == null) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    final rows = _visible;
    if (rows.isEmpty) {
      return _card(
        n,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 30, 22, 30),
          child: Text(
            _q.isNotEmpty
                ? '没找到「$_q」'
                : (_scope == 'main' ? '这里还空着，点右上角「加入」。' : '归档箱是空的。'),
            textAlign: TextAlign.center,
            style: sansStyle(t, size: 13, height: 1.6, color: n.muted),
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: n.accent,
      onRefresh: _load,
      child: ListView.builder(
        padding: EdgeInsets.only(bottom: 12 + widget.dockClearance),
        itemCount: rows.length,
        itemBuilder: (context, i) {
          final it = rows[i];
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (i > 0)
                Container(
                  color: n.paper,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Container(height: 1, color: n.rule),
                ),
              _SwipeRow(
                key: ValueKey('${it.scope}/${it.name}'),
                actions: [
                  _SwipeAction(
                    label: it.isArchived ? '还原' : '归档',
                    color: const Color(0xFF8D6BB8),
                    icon: it.isArchived
                        ? Icons.unarchive_outlined
                        : Icons.archive_outlined,
                    onTap: () => _toggleArchive(it),
                  ),
                  _SwipeAction(
                    label: '标签',
                    color: const Color(0xFF6E8CB8),
                    icon: Icons.sell_outlined,
                    onTap: () => _editTags(it),
                  ),
                  _SwipeAction(
                    label: '删除',
                    color: const Color(0xFFC0563F),
                    icon: Icons.delete_outline,
                    onTap: () => _delete(it),
                  ),
                ],
                onTap: () => _open(it),
                child: _row(
                  n,
                  t,
                  it,
                  isFirst: i == 0,
                  isLast: i == rows.length - 1,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _row(
    NoteInk n,
    Tokens t,
    VaultItem it, {
    required bool isFirst,
    required bool isLast,
  }) {
    final radius = BorderRadius.vertical(
      top: Radius.circular(isFirst ? 20 : 0),
      bottom: Radius.circular(isLast ? 20 : 0),
    );
    final meta = [
      it.isMarkdown ? '笔记' : it.kindLabel,
      it.sizeLabel,
      '${it.dateLabel} ${it.timeLabel}',
    ].where((s) => s.isNotEmpty).join(' · ');

    return Container(
      decoration: BoxDecoration(
        color: n.paper,
        borderRadius: radius,
        border: Border(
          top: isFirst ? BorderSide(color: n.rule, width: 1) : BorderSide.none,
          left: BorderSide(color: n.rule, width: 1),
          right: BorderSide(color: n.rule, width: 1),
          bottom: isLast
              ? BorderSide(color: n.rule, width: 1)
              : BorderSide.none,
        ),
        boxShadow: isFirst ? _cardShadow(n) : null,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 46,
                  height: 46,
                  child: Image(
                    image: widget.thumb?.call(it) ?? NetworkImage(it.thumbUrl),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      color: n.accent.withValues(alpha: 0.08),
                      alignment: Alignment.center,
                      child: Icon(_iconFor(it), size: 18, color: n.accent),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      it.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sansStyle(
                        t,
                        size: 14,
                        weight: FontWeight.w600,
                        color: n.ink,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      [
                        if (it.tags.isNotEmpty)
                          it.tags.map((x) => '#$x').join(' '),
                        meta,
                      ].join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sansStyle(t, size: 11.5, color: n.muted),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () => _copyPath(it),
                behavior: HitTestBehavior.opaque,
                child: SizedBox(
                  width: 38,
                  height: 38,
                  child: Icon(Icons.link_rounded, size: 16, color: n.muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconFor(VaultItem it) {
    if (it.isMarkdown) return Icons.sticky_note_2_outlined;
    switch (it.kind) {
      case 'video':
        return Icons.movie_outlined;
      case 'image':
        return Icons.image_outlined;
      case 'audio':
        return Icons.audiotrack_outlined;
      case 'doc':
        return Icons.description_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }
}

// ── 左滑露出一排动作 ────────────────────────────────────

class _SwipeAction {
  final String label;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  const _SwipeAction({
    required this.label,
    required this.color,
    required this.icon,
    required this.onTap,
  });
}

/// 拖动时直接跟手（不走动画），松手才吸附——之前那版每帧都在插值，所以显得钝。
class _SwipeRow extends StatefulWidget {
  const _SwipeRow({
    super.key,
    required this.child,
    required this.actions,
    required this.onTap,
  });

  final Widget child;
  final List<_SwipeAction> actions;
  final VoidCallback onTap;

  @override
  State<_SwipeRow> createState() => _SwipeRowState();
}

class _SwipeRowState extends State<_SwipeRow> {
  static const double _actionWidth = 60;

  double _dx = 0;

  /// 非 null 表示正在做松手吸附，值是动画起点。
  double? _from;

  double get _maxShift => -_actionWidth * widget.actions.length;

  void _start() {
    if (_from != null) setState(() => _from = null);
  }

  void _move(double delta) {
    final next = (_dx + delta).clamp(_maxShift, 0.0);
    if (next == _dx) return;
    setState(() => _dx = next);
  }

  void _settle() {
    final target = _dx < _maxShift / 2 ? _maxShift : 0.0;
    setState(() {
      _from = _dx;
      _dx = target;
    });
  }

  void _close() {
    if (_dx == 0) return;
    setState(() {
      _from = _dx;
      _dx = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final skin = HomeSkin.of(context);
    final open = _dx < -1;

    final content = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _start(),
      onHorizontalDragUpdate: (d) => _move(d.delta.dx),
      onHorizontalDragEnd: (_) => _settle(),
      onHorizontalDragCancel: _settle,
      onTap: () {
        if (open) {
          _close();
        } else {
          widget.onTap();
        }
      },
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: skin.line.withValues(alpha: 0.5)),
          ),
        ),
        child: widget.child,
      ),
    );

    final from = _from;
    final shifted = from == null
        ? Transform.translate(offset: Offset(_dx, 0), child: content)
        : TweenAnimationBuilder<double>(
            tween: Tween(begin: from, end: _dx),
            duration: const Duration(milliseconds: 170),
            curve: Curves.easeOut,
            onEnd: () {
              if (mounted) setState(() => _from = null);
            },
            builder: (context, v, child) =>
                Transform.translate(offset: Offset(v, 0), child: child),
            child: content,
          );

    return ClipRect(
      child: Stack(
        children: [
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final a in widget.actions)
                    GestureDetector(
                      onTap: () {
                        _close();
                        a.onTap();
                      },
                      child: Container(
                        width: _actionWidth - 6,
                        height: double.infinity,
                        margin: const EdgeInsets.symmetric(
                          vertical: 6,
                          horizontal: 3,
                        ),
                        decoration: BoxDecoration(
                          color: a.color,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(a.icon, size: 17, color: Colors.white),
                            const SizedBox(height: 4),
                            Text(
                              a.label,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: Colors.white,
                                height: 1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(width: 2),
                ],
              ),
            ),
          ),
          shifted,
        ],
      ),
    );
  }
}
