import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'client.dart';

part 'records_editor.dart';
part 'records_links.dart';
part 'records_model.dart';

class EngineerLearningPage extends _RecordsPage {
  const EngineerLearningPage({
    required super.client,
    required super.openLegacy,
    super.initialId,
    super.key,
  }) : super(kind: _Archive.learning);
}

class EngineerProcessPage extends _RecordsPage {
  const EngineerProcessPage({
    required super.client,
    required super.openLegacy,
    super.key,
  }) : super(kind: _Archive.process);
}

class EngineerQuestionsPage extends _RecordsPage {
  const EngineerQuestionsPage({
    required super.client,
    required super.openLegacy,
    super.key,
  }) : super(kind: _Archive.questions);
}

class _RecordsPage extends StatefulWidget {
  const _RecordsPage({
    required this.kind,
    required this.client,
    required this.openLegacy,
    this.initialId,
    super.key,
  });

  final _Archive kind;
  final EngineerClient client;
  final VoidCallback openLegacy;
  final String? initialId;

  @override
  State<_RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends State<_RecordsPage> {
  final _search = TextEditingController();
  _Json? _snapshot;
  String? _error;
  String? _status;
  bool _loading = false;
  bool _opening = false;
  bool _initialOpened = false;

  _Archive get _kind => widget.kind;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _getArchive(widget.client, _kind);
      if (!mounted) return;
      setState(() {
        _snapshot = result;
        if (!_kind.statuses(result).contains(_status)) _status = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    final id = widget.initialId;
    if (!mounted ||
        _error != null ||
        _initialOpened ||
        id == null ||
        id.isEmpty)
      return;
    _initialOpened = true;
    final entry = _objects(_snapshot?[_kind.listKey])
        .where((row) => row['id'] == id)
        .firstOrNull;
    if (entry != null) {
      await _open(entry: entry);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('这条笔记已不在档案中')));
    }
  }

  Future<void> _open({_Json? entry, bool baseline = false}) async {
    final snapshot = _snapshot;
    if (snapshot == null || _opening || _loading || _error != null) return;
    _opening = true;
    FocusScope.of(context).unfocus();
    try {
      final changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => _RecordEditor(
            kind: _kind,
            client: widget.client,
            openLegacy: widget.openLegacy,
            snapshot: snapshot,
            baseline: baseline,
            entry: entry,
          ),
        ),
      );
      if (mounted && changed == true) await _load();
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snapshot = _snapshot;
    final rows = _objects(snapshot?[_kind.listKey]).toList()
      ..sort((a, b) => _str(b['updatedAt']).compareTo(_str(a['updatedAt'])));
    final query = _search.text.trim().toLowerCase();
    final shown = rows
        .where(
          (row) =>
              (_status == null || row['status'] == _status) &&
              (query.isEmpty ||
                  row.values.whereType<String>().any(
                    (value) => value.toLowerCase().contains(query),
                  )),
        )
        .toList();
    final ready = snapshot != null && !_loading && _error == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(_kind.title),
        actions: [
          _action('刷新', Icons.refresh, _loading ? null : _load),
          _action('打开旧网页版', Icons.open_in_new, widget.openLegacy),
        ],
        bottom: _loading
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(minHeight: 3),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error != null)
                        _Notice(
                          text:
                              '${snapshot == null ? '读取失败' : '刷新失败，暂时仅显示上次列表'}：$_error',
                          error: true,
                          action: TextButton(
                            onPressed: _load,
                            child: const Text('重试'),
                          ),
                        ),
                      if (snapshot == null && _error == null)
                        const _Notice(text: '正在读取档案…'),
                      if (snapshot != null) ...[
                        if (_kind == _Archive.process)
                          Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: ListTile(
                              leading: const Icon(Icons.tune),
                              title: const Text('制程基线'),
                              subtitle: Text(
                                _day(_map(snapshot['baseline'])['updatedAt'])
                                        .isEmpty
                                    ? '参数、判据与适用范围'
                                    : '更新于 ${_day(_map(snapshot['baseline'])['updatedAt'])}',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap:
                                  ready && _baselineGroups(snapshot).isNotEmpty
                                  ? () => _open(baseline: true)
                                  : null,
                            ),
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Text(
                                _kind.listTitle,
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            FilledButton.tonalIcon(
                              style: _buttonSize,
                              onPressed:
                                  ready &&
                                      (_kind != _Archive.process ||
                                          _caseFields(snapshot).isNotEmpty)
                                  ? () => _open()
                                  : null,
                              icon: const Icon(Icons.add, size: 20),
                              label: Text(_kind.newLabel),
                            ),
                          ],
                        ),
                        if (_kind == _Archive.process &&
                            (_baselineGroups(snapshot).isEmpty ||
                                _caseFields(snapshot).isEmpty))
                          const _Notice(
                            text: '部分表单结构未读取，相关操作请用旧网页版。',
                            error: true,
                          ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            labelText: '搜索${_kind.itemName}',
                            prefixIcon: const Icon(Icons.search),
                            suffixIcon: _search.text.isNotEmpty
                                ? _action(
                                    '清除搜索',
                                    Icons.close,
                                    () => setState(_search.clear),
                                  )
                                : null,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 0,
                          children: [
                            for (final status in <String?>[
                              null,
                              ..._kind.statuses(snapshot),
                            ])
                              ChoiceChip(
                                label: Text(
                                  '${status ?? '全部'} ${status == null ? rows.length : rows.where((row) => row['status'] == status).length}',
                                ),
                                selected: _status == status,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.padded,
                                visualDensity: VisualDensity.standard,
                                onSelected: (_) =>
                                    setState(() => _status = status),
                              ),
                          ],
                        ),
                        if (shown.isEmpty)
                          _Notice(
                            text: rows.isEmpty
                                ? _kind.empty
                                : '没有符合搜索或状态条件的条目。',
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                sliver: SliverList.builder(
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final row = shown[i];
                    final metadata = [
                      row['status'],
                      row['topic'],
                      row['confidence'],
                      _day(row['updatedAt']),
                    ].map(_str).where((s) => s.isNotEmpty).join(' · ');
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(
                          _str(row['title']).isEmpty
                              ? '（无标题）'
                              : _str(row['title']),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: metadata.isEmpty
                            ? null
                            : Text(
                                metadata,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: ready ? () => _open(entry: row) : null,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _buttonSize = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(48, 48)),
  tapTargetSize: MaterialTapTargetSize.padded,
  visualDensity: VisualDensity.standard,
);

Widget _action(String tooltip, IconData icon, VoidCallback? onPressed) =>
    IconButton(
      tooltip: tooltip,
      icon: Icon(icon),
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      style: _buttonSize,
      onPressed: onPressed,
    );

class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.error = false, this.action});
  final String text;
  final bool error;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: error ? colors.errorContainer : colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              text,
              style: TextStyle(
                color: error ? colors.onErrorContainer : colors.onSurface,
              ),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}
