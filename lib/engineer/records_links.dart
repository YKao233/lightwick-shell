part of 'records.dart';

extension _RecordLinks on _RecordEditorState {
  String _linkTitle(_Link link) {
    final row = _linkIndex[link.kind]?[link.id];
    final title = _str(row?['title']);
    if (title.isNotEmpty) {
      return _str(row?['deletedAt']).isNotEmpty ? '$title（已删除）' : title;
    }
    return '${link.kind.label} · ${link.id}';
  }

  List<Widget> _linkSections() {
    final source = _readLink(_extras['source']);
    return [
      if (_kind == _Archive.questions) ...[
        _linkSection(
          '来源档案',
          [if (source != null) source],
          _LinkKind.values,
          button: source == null ? '选择来源' : '更换来源',
          edit: _editing,
          count: 1,
          replacing: true,
          onPick: (v) => _updateExtra('source', _writeLink(v)),
          onRemove: (_) => _updateExtra('source', null),
        ),
        _linkSection(
          '关联档案',
          _questionLinks,
          _LinkKind.values,
          button: '添加关联档案',
          edit: _editing,
          count: 20,
          onPick: (v) => _updateExtra(
            'links',
            [..._questionLinks, v].map(_writeLink).toList(),
          ),
          onRemove: (v) => _updateExtra(
            'links',
            _questionLinks.where((x) => x != v).map(_writeLink).toList(),
          ),
        ),
      ] else ...[
        _idSection('关联现场记录', 'fieldIds', _LinkKind.report),
        if (_kind == _Archive.process)
          _idSection('关联学习笔记', 'noteIds', _LinkKind.note),
        if (_kind == _Archive.learning && _id.isNotEmpty)
          _linkSection(
            '引用这篇笔记的案例',
            [
              for (final row
                  in _linkIndex[_LinkKind.caseEntry]?.entries ??
                      <MapEntry<String, _Json>>[])
                if (_strings(row.value['noteIds']).contains(_id))
                  (kind: _LinkKind.caseEntry, id: row.key),
            ],
            const [_LinkKind.caseEntry],
          ),
      ],
    ];
  }

  List<_Link> get _questionLinks =>
      _objects(_extras['links']).map(_readLink).whereType<_Link>().toList();

  Widget _idSection(String label, String key, _LinkKind kind) {
    final ids = _strings(_extras[key]);
    return _linkSection(
      label,
      [for (final id in ids) (kind: kind, id: id)],
      [kind],
      edit: _editing,
      count: _kind == _Archive.learning ? 20 : 30,
      button: '添加${kind.label}',
      onPick: (v) => _updateExtra(key, [...ids, v.id]),
      onRemove: (v) =>
          _updateExtra(key, ids.where((id) => id != v.id).toList()),
    );
  }

  Widget _linkSection(
    String label,
    List<_Link> links,
    List<_LinkKind> kinds, {
    String button = '',
    bool edit = false,
    int count = 0,
    bool replacing = false,
    ValueChanged<_Link>? onPick,
    ValueChanged<_Link>? onRemove,
  }) {
    final options = <_Link, _Json>{
      for (final kind in kinds)
        if (!_linkErrors.containsKey(kind))
          for (final row
              in _linkIndex[kind]?.entries ?? <MapEntry<String, _Json>>[])
            if (_str(row.value['deletedAt']).isEmpty &&
                !links.contains((kind: kind, id: row.key)) &&
                (_kind != _Archive.questions || _questionId.hasMatch(row.key)))
              (kind: kind, id: row.key): row.value,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _section(label),
        for (final kind in kinds)
          if (_linkErrors[kind] case final error?)
            _Notice(
              text: '${kind.label}读取失败，已有引用不会自动清空。$error',
              error: true,
              action: TextButton(
                style: _buttonSize,
                onPressed: _busy ? null : () => _loadLinks(kind),
                child: Text('重试读取${kind.label}'),
              ),
            ),
        for (final link in links)
          ListTile(
            contentPadding: EdgeInsets.zero,
            minTileHeight: 48,
            leading: const Icon(Icons.link),
            title: Text(
              _linkTitle(link),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(link.kind.label),
            trailing: edit
                ? _action(
                    '移除 ${_linkTitle(link)}',
                    Icons.close,
                    _busy || onRemove == null ? null : () => onRemove(link),
                  )
                : const Icon(Icons.chevron_right),
            onTap: _busy ? null : () => _preview(link),
          ),
        if (links.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              kinds.any(_linkBusy.contains)
                  ? '正在读取可用档案…'
                  : '暂无${edit ? '关联' : '引用记录'}。',
            ),
          ),
        if (edit && onPick != null)
          if (!replacing && links.length >= count)
            Text('已达到 $count 条上限。')
          else if (options.isNotEmpty)
            OutlinedButton.icon(
              style: _buttonSize,
              onPressed: _busy
                  ? null
                  : () async {
                      FocusScope.of(context).unfocus();
                      final choice = await Navigator.of(context).push<_Link>(
                        MaterialPageRoute(
                          builder: (_) =>
                              _LinkPicker(label: button, options: options),
                        ),
                      );
                      if (mounted && choice != null) onPick(choice);
                    },
              icon: const Icon(Icons.add_link),
              label: Text(button),
            )
          else if (!kinds.any(_linkBusy.contains) &&
              !kinds.any(_linkErrors.containsKey))
            const Text('没有其他可关联的档案。'),
      ],
    );
  }

  Future<void> _preview(_Link link) async {
    final row = _linkIndex[link.kind]?[link.id];
    final highlights = switch (link.kind) {
      _LinkKind.report => const {
        'process': '工序',
        'issueState': '状态',
        'equipment': '设备',
        'batch': '批次',
        'validation': '验证结果',
      },
      _LinkKind.note => const {
        'topic': '工序 / 分类',
        'status': '状态',
        'understanding': '我的理解',
        'explanation': '原理与因果',
        'questions': '尚存疑问',
      },
      _LinkKind.caseEntry => const {
        'status': '状态',
        'confidence': '置信度',
        'phenomenon': '现象',
        'facts': '事实',
        'verification': '验证与判据',
        'conclusion': '结论',
      },
    };
    final web = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_linkTitle(link)),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(link.kind.label),
            if (row == null) const Text('未能读取关联条目，可能已删除或索引尚未加载。'),
            if (row != null)
              for (final item in highlights.entries)
                if (_str(row[item.key]).isNotEmpty)
                  _content(item.value, _str(row[item.key])),
          ],
        ),
        actions: [
          TextButton(
            style: _buttonSize,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('关闭'),
          ),
          TextButton(
            style: _buttonSize,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('打开旧网页版'),
          ),
        ],
      ),
    );
    if (mounted && web == true) _legacy();
  }
}

class _LinkPicker extends StatefulWidget {
  const _LinkPicker({required this.label, required this.options});
  final String label;
  final Map<_Link, _Json> options;

  @override
  State<_LinkPicker> createState() => _LinkPickerState();
}

class _LinkPickerState extends State<_LinkPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final rows = widget.options.entries
        .where(
          (row) => [
            row.key.kind.label,
            row.key.id,
            _str(row.value['title']),
          ].any((s) => s.toLowerCase().contains(_query)),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(widget.label)),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                decoration: const InputDecoration(
                  labelText: '搜索标题或类型',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
                onChanged: (q) =>
                    setState(() => _query = q.trim().toLowerCase()),
              ),
            ),
            Expanded(
              child: rows.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('没有匹配的档案。'),
                    )
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final row = rows[i];
                        final title = _str(row.value['title']);
                        return ListTile(
                          minTileHeight: 48,
                          title: Text(
                            title.isEmpty ? '（无标题） ${row.key.id}' : title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(row.key.kind.label),
                          onTap: () => Navigator.pop(context, row.key),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
