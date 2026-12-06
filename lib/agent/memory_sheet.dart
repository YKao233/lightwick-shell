import 'package:flutter/material.dart';

import '../theme.dart';
import 'agent_material.dart';
import 'memory_client.dart';

/// 「记着的事」：把小助手记住的那些条摊开给她看，不想要的当场删，
/// 删错了能放回来，想看这条是怎么变的也能点开。
///
/// 打开时现拉一次，删完就地刷新——这层不缓存，省得删了还挂在上面。
Future<void> showMemorySheet(
  BuildContext context, {
  required MemoryClient client,
}) {
  return showConduitSheet<void>(
    context,
    builder: (_) => _MemorySheet(client: client),
  );
}

class _MemorySheet extends StatefulWidget {
  final MemoryClient client;

  const _MemorySheet({required this.client});

  @override
  State<_MemorySheet> createState() => _MemorySheetState();
}

class _MemorySheetState extends State<_MemorySheet> {
  late Future<List<MemoryFact>> _facts;
  Future<List<MemoryFact>>? _hits;
  Future<List<MemoryNote>>? _noteHits;
  final TextEditingController _search = TextEditingController();
  String _query = '';
  String? _busy;
  bool _showDropped = false;

  @override
  void initState() {
    super.initState();
    _facts = widget.client.list(includeDropped: true);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _runSearch(String raw) {
    final q = raw.trim();
    setState(() {
      _query = q;
      _hits = q.isEmpty ? null : widget.client.search(q);
      _noteHits = q.isEmpty ? null : widget.client.searchNotes(q);
    });
  }

  Future<void> _togglePin(MemoryFact fact) async {
    if (_busy != null) return;
    setState(() => _busy = fact.id);
    final ok = await widget.client.pin(fact.id, !fact.pinned);
    if (!mounted) return;
    setState(() => _busy = null);
    if (ok) {
      _reload();
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('没钉住，可能是电脑那头没连上')));
    }
  }

  void _reload() {
    setState(() {
      _facts = widget.client.list(includeDropped: true);
    });
  }

  Future<void> _forget(MemoryFact fact) async {
    if (_busy != null) return;
    setState(() => _busy = fact.id);
    final ok = await widget.client.forget(fact.id);
    if (!mounted) return;
    setState(() => _busy = null);
    if (ok) {
      _reload();
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('没删掉，可能是电脑那头没连上')));
    }
  }

  Future<void> _restore(MemoryFact fact) async {
    if (_busy != null) return;
    setState(() => _busy = fact.id);
    final ok = await widget.client.restore(fact.id);
    if (!mounted) return;
    setState(() => _busy = null);
    if (ok) {
      _reload();
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('没放回来，可能是电脑那头没连上')));
    }
  }

  Future<void> _openHistory(MemoryFact fact) async {
    final hist = await widget.client.history(fact.id);
    if (!mounted) return;
    if (hist == null || hist.versions.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('这条没改过，还是原来的说法')));
      return;
    }
    final skin = ConduitSkin.of(context);
    final t = Tokens.of(context);
    await showConduitDialog<void>(
      context,
      title: '这条是怎么变的',
      content: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hist.text,
            style: sansStyle(t, size: 14, color: skin.ink, height: 1.5),
          ),
          const SizedBox(height: 12),
          for (final v in hist.versions.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_actionLabel(v.action)} · ${_shortTime(v.at)}',
                    style: skin.detail(ctx),
                  ),
                  if (v.text.isNotEmpty)
                    Text(
                      v.text,
                      style: sansStyle(
                        t,
                        size: 14,
                        color: skin.ink,
                        height: 1.5,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
      actions: (ctx) => [
        TextButton(
          onPressed: () => Navigator.of(ctx).maybePop(),
          child: const Text('知道了'),
        ),
      ],
    );
  }

  String _actionLabel(String action) {
    switch (action) {
      case 'superseded':
        return '换了新说法';
      case 'dropped':
        return '删掉了';
      case 'restored':
        return '放回来了';
      default:
        return '改过';
    }
  }

  String _shortTime(String at) {
    if (at.length >= 16)
      return '${at.substring(5, 10)} ${at.substring(11, 16)}';
    return at;
  }

  @override
  Widget build(BuildContext context) {
    final skin = ConduitSkin.of(context);
    final t = Tokens.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('记着的事', style: skin.heading(context)),
                    const SizedBox(height: 2),
                    Text(
                      '小助手记下的都在这儿。不想要的删掉，删错了还能放回来。',
                      style: skin.detail(context),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(Icons.close, size: 19, color: skin.muted),
                tooltip: '关掉',
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: _runSearch,
            onChanged: (v) {
              if (v.trim().isEmpty && _query.isNotEmpty) _runSearch('');
            },
            style: sansStyle(t, size: 14, color: skin.ink, height: 1.4),
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜一搜：婚礼、股票、便笺…',
              hintStyle: sansStyle(t, size: 13, color: skin.muted),
              prefixIcon: Icon(Icons.search, size: 18, color: skin.muted),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _search.clear();
                        _runSearch('');
                      },
                      icon: Icon(Icons.close, size: 16, color: skin.muted),
                      tooltip: '清掉',
                    ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: skin.line),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: skin.line),
              ),
            ),
          ),
        ),
        Flexible(
          child: FutureBuilder<List<MemoryFact>>(
            future: _query.isEmpty ? _facts : _hits,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: skin.pink,
                      ),
                    ),
                  ),
                );
              }
              final all = snap.data ?? const <MemoryFact>[];
              if (_query.isNotEmpty && all.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(18, 26, 18, 34),
                  child: Text(
                    '没找到跟「$_query」有关的记忆。',
                    style: sansStyle(t, size: 12.5, color: skin.muted, height: 1.7),
                  ),
                );
              }
              final facts = [
                for (final f in all)
                  if (!f.dropped) f,
              ];
              final dropped = [
                for (final f in all)
                  if (f.dropped) f,
              ];
              if (facts.isEmpty && dropped.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(18, 26, 18, 34),
                  child: Text(
                    '还没记下什么。多聊几次，像「我周末不写作业」「我对猫毛过敏」这种，她会自己记。',
                    style: sansStyle(
                      t,
                      size: 12.5,
                      color: skin.muted,
                      height: 1.7,
                    ),
                  ),
                );
              }
              return ListView(
                primary: false,
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(14, 4, 10, 18),
                children: [
                  if (facts.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 12, 4, 12),
                      child: Text(
                        '现在没记着什么。',
                        style: sansStyle(t, size: 12.5, color: skin.muted),
                      ),
                    ),
                  for (final f in facts) ...[
                    _row(f, skin, t, dropped: false),
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: skin.line.withValues(alpha: 0.55),
                    ),
                  ],
                  if (_query.isNotEmpty && _noteHits != null)
                    FutureBuilder<List<MemoryNote>>(
                      future: _noteHits,
                      builder: (ctx, noteSnap) {
                        final notes = noteSnap.data ?? const <MemoryNote>[];
                        if (notes.isEmpty) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '日记里也提到',
                                style: sansStyle(t, size: 11, color: skin.muted),
                              ),
                              const SizedBox(height: 6),
                              for (final n in notes)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Text(
                                    '${n.date} · ${n.text}',
                                    style: sansStyle(
                                        t, size: 13, color: skin.ink, height: 1.5),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  if (dropped.isNotEmpty) ...[
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => _showDropped = !_showDropped),
                      icon: Icon(
                        _showDropped ? Icons.expand_less : Icons.expand_more,
                        size: 17,
                        color: skin.muted,
                      ),
                      label: Text(
                        _showDropped ? '收起删掉的' : '删掉的（${dropped.length}）',
                        style: sansStyle(t, size: 11.5, color: skin.muted),
                      ),
                    ),
                    if (_showDropped)
                      for (final f in dropped) ...[
                        _row(f, skin, t, dropped: true),
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: skin.line.withValues(alpha: 0.35),
                        ),
                      ],
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _row(MemoryFact f, ConduitSkin skin, Tokens t, {required bool dropped}) {
    // 后端换成 Hermes 之后，记忆只读；只读行不显示钉住 / 历史 / 删除按钮。
    final readOnly = f.source.startsWith('hermes');
    final busy = _busy == f.id;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 0, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  f.pinned ? '★  ${f.text}' : f.text,
                  style: dropped
                      ? sansStyle(
                          t,
                          size: 13.5,
                          color: skin.muted,
                          height: 1.5,
                        ).copyWith(decoration: TextDecoration.lineThrough)
                      : sansStyle(t, size: 13.5, color: skin.ink, height: 1.5),
                ),
                if (f.kind.isNotEmpty && f.kind != 'fact')
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      dropped
                          ? '${_kindLabel(f.kind)} · 已删掉'
                          : _kindLabel(f.kind),
                      style: sansStyle(
                        t,
                        size: 10.5,
                        color: skin.muted,
                        height: 1.2,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (!dropped && !readOnly)
            IconButton(
              onPressed: busy ? null : () => _togglePin(f),
              icon: Icon(
                f.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                size: 18,
                color: f.pinned ? skin.pink : skin.muted,
              ),
              tooltip: f.pinned ? '取消钉住' : '钉住（一直记着）',
              constraints: const BoxConstraints(
                minWidth: ConduitSkin.target,
                minHeight: ConduitSkin.target,
              ),
              visualDensity: VisualDensity.standard,
            ),
          if (!dropped && !readOnly)
            IconButton(
              onPressed: busy ? null : () => _openHistory(f),
              icon: Icon(Icons.history, size: 18, color: skin.muted),
              tooltip: '改过几次',
              constraints: const BoxConstraints(
                minWidth: ConduitSkin.target,
                minHeight: ConduitSkin.target,
              ),
              visualDensity: VisualDensity.standard,
            ),
          if (!readOnly)
          IconButton(
            onPressed: busy ? null : () => dropped ? _restore(f) : _forget(f),
            icon: busy
                ? SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: skin.pink,
                    ),
                  )
                : Icon(
                    dropped ? Icons.restore : Icons.delete_outline,
                    size: 18,
                    color: skin.muted,
                  ),
            tooltip: dropped ? '放回来' : '删掉这条',
            constraints: const BoxConstraints(
              minWidth: ConduitSkin.target,
              minHeight: ConduitSkin.target,
            ),
            visualDensity: VisualDensity.standard,
          ),
        ],
      ),
    );
  }

  String _kindLabel(String kind) {
    switch (kind) {
      case 'preference':
        return '她的偏好';
      case 'plan':
        return '她的安排';
      case 'person':
        return '身边的人和事';
      case 'event':
        return '发生过的事';
      default:
        return '关于她';
    }
  }
}
