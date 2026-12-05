part of 'records.dart';

class _RecordEditor extends StatefulWidget {
  const _RecordEditor({
    required this.kind,
    required this.client,
    required this.openLegacy,
    required this.snapshot,
    required this.baseline,
    this.entry,
  });

  final _Archive kind;
  final EngineerClient client;
  final VoidCallback openLegacy;
  final _Json snapshot;
  final bool baseline;
  final _Json? entry;

  @override
  State<_RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<_RecordEditor> {
  final _scroll = ScrollController();
  final _controls = <String, TextEditingController>{};
  final _extras = <String, dynamic>{};
  final _linkIndex = <_LinkKind, Map<String, _Json>>{};
  final _linkBusy = <_LinkKind>{};
  final _linkErrors = <_LinkKind, String>{};
  late _Json _snapshot, _entry, _base;
  late List<_Group> _groups;
  late bool _editing;
  bool _busy = false,
      _conflicted = false,
      _changed = false,
      _backDialog = false;
  bool _unconfirmedCreate = false;
  String? _error, _info;

  _Archive get _kind => widget.kind;
  bool get _baseline => widget.baseline;
  String get _id => _str(_entry['id']);
  Iterable<_Field> get _fields => _groups.expand((g) => g.fields);
  bool get _dirty => _editing && !_equal(_values(), _base);
  List<_LinkKind> get _lookupKinds => _baseline
      ? const []
      : switch (_kind) {
          _Archive.learning => const [_LinkKind.report, _LinkKind.caseEntry],
          _Archive.process => const [_LinkKind.report, _LinkKind.note],
          _Archive.questions => _LinkKind.values,
        };

  List<_Group> _groupsFor(_Json snapshot) =>
      _baseline ? _baselineGroups(snapshot) : _kind.groups(snapshot);

  @override
  void initState() {
    super.initState();
    _snapshot = widget.snapshot;
    _groups = _groupsFor(_snapshot);
    _entry = _baseline ? _map(_snapshot['baseline']) : widget.entry ?? {};
    _editing = !_baseline && widget.entry == null;
    _base = _flatten(_entry, _snapshot);
    for (final field in _fields) {
      _controls[field.path] = TextEditingController(
        text: _str(_base[field.path]),
      );
    }
    _apply(_base);
    for (final kind in _lookupKinds) {
      _loadLinks(kind);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    for (final controller in _controls.values) {
      controller.dispose();
    }
    super.dispose();
  }

  _Json _flatten(_Json entry, _Json snapshot) {
    if (_baseline) {
      final sections = _map(entry['values']);
      return {
        for (final f in _fields) f.path: _str(_map(sections[f.group])[f.key]),
      };
    }
    return {
      for (final f in _fields) f.path: _str(entry[f.key]),
      'status': _str(entry['status']).isNotEmpty
          ? entry['status']
          : _kind.statuses(snapshot).first,
      if (_kind == _Archive.process) ...{
        'confidence': _str(entry['confidence']).isNotEmpty
            ? entry['confidence']
            : _kind.confidence(snapshot).first,
        'noteIds': _strings(entry['noteIds']),
      },
      if (_kind != _Archive.questions) 'fieldIds': _strings(entry['fieldIds']),
      if (_kind == _Archive.questions) ...{
        'source': switch (_readLink(entry['source'])) {
          final link? => _writeLink(link),
          _ => null,
        },
        'links': _objects(entry['links'])
            .map(_readLink)
            .whereType<_Link>()
            .map(_writeLink)
            .toList(),
      },
    };
  }

  _Json _values() => {
    for (final f in _fields) f.path: _controls[f.path]!.text,
    ..._extras,
  };

  void _apply(_Json values) {
    for (final field in _fields) {
      final controller = _controls[field.path]!;
      final text = _str(values[field.path]);
      if (controller.text != text) controller.text = text;
    }
    _extras
      ..clear()
      ..addEntries(
        values.entries.where((pair) => !_controls.containsKey(pair.key)),
      );
  }

  Future<void> _loadLinks(_LinkKind kind) async {
    if (!_linkBusy.add(kind)) return;
    setState(() => _linkErrors.remove(kind));
    try {
      final response = await widget.client.get(kind.path);
      if (response[kind.listKey] is! List)
        throw const FormatException('关联列表格式不完整。');
      final current = {
        for (final row in _objects(response[kind.listKey]))
          if (_str(row['id']).isNotEmpty) _str(row['id']): row,
      };
      if (mounted) setState(() => _linkIndex[kind] = current);
    } catch (e) {
      if (mounted) setState(() => _linkErrors[kind] = _message(e));
    } finally {
      if (mounted) setState(() => _linkBusy.remove(kind));
    }
  }

  void _notice(String text) {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = text;
      _info = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _back() async {
    if (_busy || _backDialog) return;
    if (_dirty) {
      _backDialog = true;
      final discard = await _confirm(context, '放弃修改？', '当前输入还没有保存。', '放弃修改');
      _backDialog = false;
      if (!discard || !mounted) return;
    }
    Navigator.of(context).pop(_changed);
  }

  String? _validate(_Json values) {
    for (final field in _fields) {
      if (_str(values[field.path]).runes.length > field.limit)
        return '${field.label}不能超过 ${field.limit} 字。';
    }
    if (_baseline) return null;
    if (_str(values['title']).isEmpty) return '请填写${_fields.first.label}。';
    if (!_kind.statuses(_snapshot).contains(values['status']))
      return '请选择一个有效状态。';
    switch (_kind) {
      case _Archive.learning:
        if (values['status'] != '待确认' && _str(values['evidence']).isEmpty)
          return '离开「待确认」前，请填写验证证据。';
        if (!_learningBody.any((key) => _str(values[key]).isNotEmpty))
          return '请至少填写一项理解、原理、验证证据、疑问、下一步或会话断点。';
      case _Archive.process:
        if (!_kind.confidence(_snapshot).contains(values['confidence']))
          return '请选择一个有效置信度。';
        if (!_caseFields(_snapshot)
            .any((field) => _str(values[field.path]).isNotEmpty))
          return '请至少填写一项案例正文。';
      case _Archive.questions:
        if (values['status'] == '已解决' && _str(values['answer']).isEmpty)
          return '标记「已解决」前，请填写结论。';
        final source = _readLink(values['source']);
        final links = _objects(values['links'])
            .map(_readLink)
            .whereType<_Link>();
        if ((source != null && !_questionId.hasMatch(source.id)) ||
            links.any((l) => !_questionId.hasMatch(l.id)))
          return '来源或关联编号不合法，请重新选择。';
        if (links.length > 20) return '最多可关联 20 条档案。';
    }
    final limit = _kind == _Archive.process ? 30 : 20;
    for (final key in ['fieldIds', 'noteIds']) {
      final ids = _strings(values[key]);
      if (ids.length > limit || ids.any((id) => id.isEmpty || id.length > 64))
        return '关联条目无效，或超过每类 $limit 条上限。';
    }
    return null;
  }

  _Json _saveBody(_Json values) {
    final revision = _snapshot['revision'];
    if (_baseline) {
      final nested = <String, _Json>{};
      for (final f in _fields) {
        (nested[f.group] ??= {})[f.key] = values[f.path];
      }
      return {'revision': revision, 'action': 'baseline', 'values': nested};
    }
    final raw = {...values, if (_id.isNotEmpty) 'id': _id};
    if (_kind == _Archive.learning &&
        _equal(raw['fieldIds'], _base['fieldIds'])) {
      raw.remove('fieldIds'); // 服务端保留既有现场关联，不依赖关联索引读取成功。
    }
    return {
      'revision': revision,
      if (_kind == _Archive.process) 'action': 'case',
      if (_kind == _Archive.questions) 'action': 'save',
      _kind.objectKey: raw,
    };
  }

  Future<void> _save() async {
    if (_busy || _conflicted || !_editing) return;
    final values = _values();
    for (final field in _fields) {
      values[field.path] = _str(values[field.path]).trim();
    }
    final invalid = _validate(values);
    if (invalid != null) {
      _notice(invalid);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final result = await widget.client.post(_kind.path, _saveBody(values));
      if (!mounted) return;
      final saved = _map(result[_baseline ? 'baseline' : _kind.objectKey]);
      if (result['revision'] is! int ||
          saved.isEmpty ||
          (!_baseline && _str(saved['id']).isEmpty)) {
        _uncertainSave();
        return;
      }
      setState(() {
        _snapshot = {..._snapshot, 'revision': result['revision']};
        _entry = saved;
        _base = _flatten(saved, _snapshot);
        _apply(_base);
        _editing = false;
        _changed = true;
        _info = '已保存。';
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e) {
      if (!mounted) return;
      if (!_baseline &&
          _id.isEmpty &&
          (e is! EngineerApiException || e.status <= 0 || e.status >= 500)) {
        _uncertainSave();
      } else {
        _writeFailed(e);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _uncertainSave() {
    setState(() {
      _conflicted = true;
      _changed = true;
      _unconfirmedCreate = !_baseline && _id.isEmpty;
    });
    _notice(
      _unconfirmedCreate
          ? '未能确认是否新建成功。请复制当前内容，返回列表核对，避免重复新建。'
          : '未能确认保存结果，当前输入已保留。请核对最新版本。',
    );
  }

  void _writeFailed(Object e) {
    if (e is EngineerApiException && (e.status == 409 || e.status == 404)) {
      setState(() {
        _conflicted = true;
        _changed = true;
      });
      _notice('档案版本已变化，当前输入仍在。先读取并核对最新版本，再保存或删除。');
    } else {
      _notice(_message(e));
    }
  }

  Future<void> _delete() async {
    if (_busy || _conflicted || _editing || _id.isEmpty) return;
    final yes = await _confirm(
      context,
      '删除${_kind.itemName}？',
      '将删除「${_str(_entry['title'])}」。原网页中引用这条档案的关联不会自动更新。',
      '确认删除',
    );
    if (!mounted || !yes || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final result = await widget.client.post(_kind.path, {
        'revision': _snapshot['revision'],
        'action': _kind == _Archive.process ? 'delete-case' : 'delete',
        (_kind == _Archive.process ? 'caseId' : 'id'): _id,
      });
      if (!mounted) return;
      if (result['deleted'] != _id) {
        setState(() {
          _conflicted = true;
          _changed = true;
        });
        _notice('未能确认删除结果，请核对最新档案。');
        return;
      }
      _changed = true;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) _writeFailed(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reviewConflict() async {
    if (_busy || _unconfirmedCreate) return;
    setState(() => _busy = true);
    try {
      final latest = await _getArchive(widget.client, _kind);
      if (!mounted) return;
      final freshGroups = _groupsFor(latest);
      final freshPaths = freshGroups
          .expand((g) => g.fields.map((f) => f.path))
          .toList();
      if (!_equal(freshPaths, _fields.map((f) => f.path).toList())) {
        _notice('表单结构已变更。请先复制当前草稿，再返回并重新打开档案。');
        return;
      }
      final entry = _baseline
          ? _map(latest['baseline'])
          : _id.isEmpty
          ? <String, dynamic>{}
          : _objects(latest[_kind.listKey])
                .where((item) => item['id'] == _id)
                .firstOrNull;
      if (entry == null) {
        _notice('这条档案已被删除。当前输入已保留，可以复制，不会自动重新新建。');
        return;
      }
      final remote = _flatten(entry, latest);
      final local = _values();
      final merged = {...remote};
      final overlaps = <String>[];
      for (final key in local.keys) {
        if (_equal(local[key], _base[key])) continue;
        merged[key] = local[key];
        if (!_equal(remote[key], _base[key]) &&
            !_equal(remote[key], local[key]))
          overlaps.add(key);
      }
      var useLocal = true;
      if (overlaps.isNotEmpty) {
        final decision = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('有字段同时被修改'),
            scrollable: true,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('下列字段显示服务器版本。请选用哪一方的值；未冲突的内容会合并，不会立即写入。'),
                for (final key in overlaps)
                  _content(_label(key), _display(remote[key])),
              ],
            ),
            actions: [
              TextButton(
                style: _buttonSize,
                onPressed: () => Navigator.pop(context),
                child: const Text('暂不合并'),
              ),
              TextButton(
                style: _buttonSize,
                onPressed: () => Navigator.pop(context, false),
                child: const Text('冲突项用服务器值'),
              ),
              TextButton(
                style: _buttonSize,
                onPressed: () => Navigator.pop(context, true),
                child: const Text('冲突项保留我的值'),
              ),
            ],
          ),
        );
        if (!mounted || decision == null) return;
        useLocal = decision;
      }
      if (!useLocal) {
        for (final key in overlaps) {
          merged[key] = remote[key];
        }
      }
      setState(() {
        _snapshot = latest;
        _groups = freshGroups;
        _entry = entry;
        _base = remote;
        _apply(merged);
        _conflicted = false;
        _error = null;
        _info = _editing ? '已核对最新版本，合并内容还没有保存。' : '已显示最新版本。请再次核对后操作。';
      });
    } catch (e) {
      if (mounted) _notice('读取最新版本失败：${_message(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _label(String key) =>
      _fields.where((f) => f.path == key).firstOrNull?.label ??
      switch (key) {
        'status' => '状态',
        'confidence' => '置信度',
        'fieldIds' => '关联现场',
        'noteIds' => '关联笔记',
        'source' => '来源档案',
        'links' => '关联档案',
        _ => key,
      };

  String _display(Object? value) {
    if (value is String) return value.isEmpty ? '（空）' : value;
    if (value == null || value is List && value.isEmpty) return '（无）';
    if (value is Map) {
      final link = _readLink(value);
      if (link != null) return this._linkTitle(link);
    }
    if (value is List) return value.map(_display).join('\n');
    return value.toString();
  }

  Future<void> _copyDraft() async {
    final text = _values().entries
        .map((e) => '${_label(e.key)}\n${_display(e.value)}')
        .join('\n\n');
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已复制当前内容')));
    } catch (_) {
      if (mounted) _notice('复制失败。当前内容未改动，可在输入框中手动复制。');
    }
  }

  void _updateExtra(String key, Object? value) =>
      setState(() => _extras[key] = value);

  // Old web stays available without dropping the editor route or its input.
  void _legacy() {
    FocusScope.of(context).unfocus();
    widget.openLegacy();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _action('返回', Icons.arrow_back, _busy ? null : _back),
          title: Text(
            _baseline
                ? '制程基线'
                : _id.isEmpty
                ? _kind.newLabel
                : _kind.itemName,
          ),
          actions: [
            if (_editing)
              TextButton(
                style: _buttonSize,
                onPressed: _busy || _conflicted ? null : _save,
                child: const Text('保存'),
              )
            else
              TextButton(
                style: _buttonSize,
                onPressed: _busy || _conflicted
                    ? null
                    : () => setState(() {
                        _editing = true;
                        _info = null;
                      }),
                child: const Text('编辑'),
              ),
            _action('打开旧网页版', Icons.open_in_new, _busy ? null : _legacy),
          ],
          bottom: _busy
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(3),
                  child: LinearProgressIndicator(minHeight: 3),
                )
              : null,
        ),
        body: SafeArea(
          top: false,
          child: ListView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              if (_error != null) _Notice(text: _error!, error: true),
              if (_info != null) _Notice(text: _info!),
              if (_conflicted)
                Wrap(
                  spacing: 8,
                  children: [
                    if (!_unconfirmedCreate)
                      OutlinedButton(
                        style: _buttonSize,
                        onPressed: _busy ? null : _reviewConflict,
                        child: const Text('核对最新版本'),
                      ),
                    TextButton(
                      style: _buttonSize,
                      onPressed: _busy ? null : _copyDraft,
                      child: const Text('复制当前内容'),
                    ),
                  ],
                ),
              if (!_editing && !_baseline)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SelectableText(
                    _str(_base['title']),
                    style: text.headlineSmall,
                  ),
                ),
              if (_day(_entry['updatedAt']).isNotEmpty)
                Text('更新于 ${_day(_entry['updatedAt'])}', style: text.bodySmall),
              if (!_baseline) ...[
                _choice('status', '状态', _kind.statuses(_snapshot)),
                if (_kind == _Archive.process)
                  _choice('confidence', '置信度', _kind.confidence(_snapshot)),
              ],
              for (final group in _groups) ...[
                _section(group.label, note: group.note),
                for (final f in group.fields)
                  if (_editing)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TextField(
                        controller: _controls[f.path],
                        enabled: !_busy,
                        minLines: f.single ? 1 : 2,
                        maxLines: f.single ? 1 : 8,
                        textInputAction: f.single
                            ? TextInputAction.next
                            : TextInputAction.newline,
                        decoration: InputDecoration(
                          labelText: f.label,
                          hintText: f.hint.isEmpty ? null : f.hint,
                          hintMaxLines: 2,
                          border: const OutlineInputBorder(),
                          helperText: f.key == 'title' ? '必填' : null,
                        ),
                      ),
                    )
                  else if (f.key != 'title' || _baseline)
                    if (_str(_base[f.path]).isNotEmpty)
                      _content(f.label, _str(_base[f.path])),
                if (!_editing &&
                    group.fields.every(
                      (f) => f.key == 'title' || _str(_base[f.path]).isEmpty,
                    ))
                  Text('暂无内容', style: text.bodyMedium),
              ],
              if (!_baseline) ...this._linkSections(),
              if (!_baseline &&
                  _kind == _Archive.learning &&
                  _id.isNotEmpty) ...[
                _section('待确认建议'),
                if (_objects(_entry['proposals']).isEmpty) const Text('暂无建议。'),
                for (final p in _objects(_entry['proposals']))
                  _content(
                    [
                      _str(p['state']),
                      _str(p['source']),
                    ].where((v) => v.isNotEmpty).join(' · '),
                    _str(p['text']),
                  ),
              ],
              const SizedBox(height: 20),
              if (_editing)
                FilledButton(
                  style: _buttonSize,
                  onPressed: _busy || _conflicted ? null : _save,
                  child: const Text('保存'),
                ),
              if (!_editing && !_baseline && _kind.canDelete && _id.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: _buttonSize.copyWith(
                      foregroundColor: WidgetStatePropertyAll(
                        Theme.of(context).colorScheme.error,
                      ),
                    ),
                    icon: const Icon(Icons.delete_outline),
                    label: Text('删除${_kind.itemName}'),
                    onPressed: _busy || _conflicted ? null : _delete,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _choice(String key, String label, List<String> choices) {
    final current = _str(_extras[key]);
    if (!_editing) return _content(label, current);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 4,
          ),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: choices.contains(current) ? current : null,
            hint: const Text('请选择'),
            isExpanded: true,
            onChanged: _busy
                ? null
                : (value) {
                    if (value != null) setState(() => _extras[key] = value);
                  },
            items: [
              for (final value in choices)
                DropdownMenuItem(value: value, child: Text(value)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(String label, {String note = ''}) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(label, style: Theme.of(context).textTheme.titleMedium),
        ),
        if (note.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(note)),
      ],
    ),
  );

  Widget _content(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty)
          Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 3),
        SelectableText(value),
      ],
    ),
  );
}
