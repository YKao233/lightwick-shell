import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'client.dart';

const _api = '/api/engineer/reports';
const _mark = '\u2063';
const _indexBase = 0xe000;
const _maxChars = 20000;
const _maxPhotos = 12;
const _mb = 1024 * 1024;
const _tap = Size(44, 44);
const _fields = <String, String>{
  'title': '标题',
  'date': '日期',
  'equipment': '设备',
  'process': '工序',
  'batch': '批次',
  'summary': '摘要',
  'facts': '现场事实',
  'judgment': '初步判断',
  'validation': '验证结果与证据',
  'action': '后续措施',
  'owner': '负责人',
  'deadline': '期限',
  'help': '需要协助',
  'mentions': '涉及人员',
  'exclusions': '不纳入汇报',
};
const _choices = <String, (String, List<String>)>{
  'type': ('汇报类型', ['现场快报', '异常分析', '试验验证', '改善进展', '交接', '周报']),
  'issueState': ('问题状态', ['跟进中', '待验证', '已关闭']),
  'reportState': ('汇报状态', ['草稿', '可汇报', '已手动发送']),
};

typedef _Json = Map<String, dynamic>;

String _str(Object? value) => value is String ? value : '';
List<_Json> _maps(Object? value) =>
    value is List ? value.whereType<_Json>().toList(growable: false) : const [];
List<String> _files(_Json entry) {
  final value = entry['images'];
  return value is List ? value.whereType<String>().toList() : const [];
}

List<_Json> _entries(_Json? report) => _maps(report?['entries']);
String _id(_Json? report) => _str(report?['id']);
String _title(_Json? report) =>
    _str(report?['title']).isEmpty ? '无题' : _str(report?['title']);
String _choice(_Json? report, String key) {
  final options = _choices[key]!.$2;
  final value = _str(report?[key]);
  return options.contains(value) ? value : options.first;
}

bool _deleted(_Json report) => _str(report['deletedAt']).isNotEmpty;
bool _archived(_Json report) => _str(report['archivedAt']).isNotEmpty;
String _sortKey(_Json report) => _str(report['updatedAt']).isEmpty
    ? _str(report['date'])
    : _str(report['updatedAt']);
String _dateOnly(String value) =>
    RegExp(r'^\d{4}-\d{2}-\d{2}').stringMatch(value) ?? value;
String _today() => _dateOnly(DateTime.now().toIso8601String());
String _readable(String text) =>
    text.replaceAll(RegExp(r'[\u2063\uE000-\uE0FF]'), '');
String _error(Object error) => error is EngineerApiException
    ? (error.status == 401 ? '登录已失效，请重新连接手帐后再试。' : error.message)
    : '操作未完成，请检查连接后再试。';

_Json _payload(_Json? report) => {
  if (_id(report).isNotEmpty) 'id': _id(report),
  'mode': report == null
      ? 'field'
      : _str(report['mode']).isEmpty
      ? 'legacy'
      : report['mode'],
  for (final key in _fields.keys) key: _str(report?[key]),
  for (final key in _choices.keys) key: _choice(report, key),
  'title': _title(report),
  'date': _str(report?['date']).isEmpty ? _today() : report!['date'],
};

class _FieldStore extends ChangeNotifier {
  _FieldStore(this.client);

  final EngineerClient client;
  int? revision;
  List<_Json> reports = const [];

  _Json? report(String id) {
    for (final item in reports) {
      if (_id(item) == id) return item;
    }
    return null;
  }

  Future<void> load() async {
    final data = await client.get(_api);
    final current = data['revision'];
    if (current is! int ||
        data['reports'] is! List ||
        (data['reports'] as List).any(
          (item) => item is! _Json || _id(item).isEmpty,
        )) {
      throw const FormatException('Invalid report list');
    }
    revision = current;
    reports = _maps(data['reports']);
    notifyListeners();
  }

  Future<_Json> save(int base, _Json body) async {
    final data = await client.post(_api, {'revision': base, 'report': body});
    final current = data['revision'];
    final updated = data['report'];
    if (current is! int || updated is! _Json || _id(updated).isEmpty) {
      throw const FormatException('Invalid saved report');
    }
    revision = current;
    reports = [updated, ...reports.where((r) => _id(r) != _id(updated))];
    notifyListeners();
    return updated;
  }

  // A parent route may go away while a request in a child route is finishing.
  bool _closed = false;

  @override
  void notifyListeners() {
    if (!_closed) super.notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

enum _Scope {
  active('现场', '还没有现场记录'),
  archived('已归档', '没有归档的记录'),
  trash('回收站', '回收站是空的');

  const _Scope(this.label, this.empty);
  final String label;
  final String empty;

  bool contains(_Json report) => switch (this) {
    active => !_deleted(report) && !_archived(report),
    archived => !_deleted(report) && _archived(report),
    trash => _deleted(report),
  };
}

class EngineerFieldPage extends StatefulWidget {
  const EngineerFieldPage({
    required this.client,
    required this.openLegacy,
    this.initialId,
    super.key,
  });

  final EngineerClient client;
  final VoidCallback openLegacy;
  final String? initialId;

  @override
  State<EngineerFieldPage> createState() => _EngineerFieldPageState();
}

class _EngineerFieldPageState extends State<EngineerFieldPage> {
  late final _FieldStore _store = _FieldStore(widget.client);
  _Scope _scope = _Scope.active;
  final _search = TextEditingController();
  String? _problem;
  bool _loading = false;
  bool _initialOpened = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _store.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _problem = null;
    });
    try {
      await _store.load();
    } catch (error) {
      if (mounted) setState(() => _problem = _error(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    final id = widget.initialId;
    if (!mounted ||
        _problem != null ||
        _initialOpened ||
        id == null ||
        id.isEmpty)
      return;
    _initialOpened = true;
    if (_store.reports.any((report) => _id(report) == id)) {
      await _openReport(id);
    } else {
      _notice(context, '这条记录已不在档案中');
    }
  }

  Future<void> _openReport(String id) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) =>
          _FieldDetail(store: _store, id: id, openLegacy: widget.openLegacy),
    ),
  );

  Future<void> _newReport() async {
    final saved = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => _FieldEditor(store: _store, revision: _store.revision!),
      ),
    );
    if (!mounted || saved == null) return;
    _notice(context, '现场记录已保存');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: _appBar('现场记录'),
    body: SafeArea(
      top: false,
      child: ListenableBuilder(listenable: _store, builder: _buildList),
    ),
  );

  Widget _buildList(BuildContext context, Widget? child) {
    final t = Tokens.of(context);
    final loaded = _store.revision != null;
    final pool = _store.reports.where(_scope.contains).toList()
      ..sort((a, b) => _sortKey(b).compareTo(_sortKey(a)));
    final query = _search.text.trim().toLowerCase();
    final shown = pool
        .where(
          (r) =>
              query.isEmpty ||
              '${_title(r)}\n${_searchText(r)}'.toLowerCase().contains(query),
        )
        .toList();
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: 1 + shown.length,
      itemBuilder: (context, index) {
        if (index != 0) return _row(shown[index - 1]);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: loaded && !_loading ? _newReport : null,
                  style: FilledButton.styleFrom(minimumSize: _tap),
                  icon: const Icon(Icons.add),
                  label: const Text('新建记录'),
                ),
                _button('刷新', _loading ? null : _load),
                _button('旧版网页', widget.openLegacy),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: '搜索标题或正文',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final scope in _Scope.values)
                  ChoiceChip(
                    label: Text(scope.label),
                    selected: _scope == scope,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    visualDensity: VisualDensity.standard,
                    onSelected: (_) => setState(() => _scope = scope),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_loading)
              const LinearProgressIndicator(semanticsLabel: '正在读取现场记录'),
            if (_problem case final problem?)
              _status(context, problem, error: true),
            if (loaded)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  query.isEmpty
                      ? '${pool.length} 条记录'
                      : '${shown.length} / ${pool.length} 条记录',
                  style: TextStyle(color: t.wob),
                ),
              ),
            if (loaded && shown.isEmpty)
              Text(query.isEmpty ? _scope.empty : '没有匹配的记录，试试换个关键词。'),
          ],
        );
      },
    );
  }

  Widget _row(_Json report) {
    final t = Tokens.of(context);
    final excerpt = _searchText(report).trim();
    final entries = _entries(report);
    final photoCount = entries.isEmpty
        ? _loosePhotos(report).length
        : entries.expand(_files).toSet().length;
    final date = _dateOnly(_sortKey(report));
    return Card(
      color: t.panel,
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        title: Text(
          _title(report),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (excerpt.isNotEmpty)
              Text(excerpt, maxLines: 2, overflow: TextOverflow.ellipsis),
            Text(
              [
                if (date.isNotEmpty) date,
                if (photoCount > 0) '$photoCount 张图',
              ].join(' · '),
              style: TextStyle(color: t.wob),
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        minTileHeight: 56,
        onTap: _loading ? null : () => _openReport(_id(report)),
      ),
    );
  }
}

String _searchText(_Json report) {
  final text = _entries(report)
      .map((e) => _readable(_str(e['text'])))
      .join('\n\n');
  return text.isNotEmpty
      ? text
      : '${_str(report['summary'])}\n${_str(report['facts'])}';
}

AppBar _appBar(String title) => AppBar(
  title: Text(title),
  leading: Builder(
    builder: (context) => Navigator.of(context).canPop()
        ? BackButton(style: IconButton.styleFrom(minimumSize: _tap))
        : const SizedBox.shrink(),
  ),
  automaticallyImplyLeading: false,
);

Widget _button(String label, VoidCallback? action) => TextButton(
  onPressed: action,
  style: TextButton.styleFrom(minimumSize: _tap),
  child: Text(label),
);

Widget _status(BuildContext context, String message, {bool error = false}) =>
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Semantics(
        liveRegion: true,
        child: Text(
          message,
          style: TextStyle(
            color: error
                ? Theme.of(context).colorScheme.error
                : Tokens.of(context).wob,
          ),
        ),
      ),
    );

void _notice(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

Future<bool> _confirm(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        scrollable: true,
        actions: [
          _button('取消', () => Navigator.pop(context, false)),
          _button(action, () => Navigator.pop(context, true)),
        ],
      ),
    ) ??
    false;

class _Photo {
  const _Photo.saved(String this.file, this.label) : bytes = null;
  const _Photo.fresh(Uint8List this.bytes) : file = null, label = '';
  final String? file;
  final String label;
  final Uint8List? bytes;
}

// An entry is text blocks interleaved with photos. Keeping the position markers
// out of the editor prevents invisible glyphs, broken references and misnumbering.
class _Paper {
  _Paper(_Json? entry, _Json? report) {
    final labels = {
      for (final value in _maps(report?['attachments']))
        _str(value['file']): _str(value['label']),
    };
    final files = entry == null ? const <String>[] : _files(entry);
    final value = _str(entry?['text']);
    var offset = 0;
    var seq = 0;
    final used = <int>{};
    for (final match in RegExp(r'\u2063([\uE000-\uE0FF])?').allMatches(value)) {
      final indexChar = match.group(1);
      final index = indexChar == null
          ? seq
          : indexChar.codeUnitAt(0) - _indexBase;
      seq = index >= seq ? index + 1 : seq + 1;
      if (index < files.length) {
        text.add(_readable(value.substring(offset, match.start)));
        final file = files[index];
        photos.add(_Photo.saved(file, labels[file] ?? ''));
        used.add(index);
        offset = match.end;
      }
    }
    text.add(_readable(value.substring(offset)));
    // Older entries list photos without position markers. Show them at the end.
    for (var i = 0; i < files.length; i++) {
      if (!used.contains(i)) {
        photos.add(_Photo.saved(files[i], labels[files[i]] ?? ''));
        text.add('');
      }
    }
  }

  final text = <String>[];
  final photos = <_Photo>[];
}

Future<void> _copy(BuildContext context, String text) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) _notice(context, '已复制文字');
  } catch (_) {
    if (context.mounted) _notice(context, '无法写入剪贴板，可长按正文手动复制。');
  }
}

Widget _image(
  EngineerClient client,
  _Photo photo,
  String alt, {
  bool full = false,
}) {
  Widget failed(BuildContext context, Object error, StackTrace? trace) =>
      const Center(child: Text('图片暂不可读'));
  final bytes = photo.bytes;
  return bytes != null
      ? Image.memory(
          bytes,
          cacheWidth: full ? null : 840,
          fit: BoxFit.contain,
          semanticLabel: alt,
          errorBuilder: failed,
        )
      : Image.network(
          client
              .url('/api/engineer/image/${Uri.encodeComponent(photo.file!)}')
              .toString(),
          headers: client.headers,
          cacheWidth: full ? null : 840,
          fit: BoxFit.contain,
          semanticLabel: alt,
          errorBuilder: failed,
        );
}

Widget _photoView(
  BuildContext context,
  EngineerClient client,
  _Photo photo,
  String alt,
) {
  final t = Tokens.of(context);
  return Material(
    color: t.panel,
    borderRadius: BorderRadius.circular(R.md),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => Scaffold(
            appBar: _appBar('查看照片'),
            body: SafeArea(
              child: Center(
                child: InteractiveViewer(
                  child: _image(client, photo, alt, full: true),
                ),
              ),
            ),
          ),
        ),
      ),
      child: AspectRatio(aspectRatio: 4 / 3, child: _image(client, photo, alt)),
    ),
  );
}

List<Widget> _paperView(
  BuildContext context,
  EngineerClient client,
  _Paper paper, {
  int offset = 0,
}) => [
  for (var i = 0; i < paper.text.length; i++) ...[
    if (paper.text[i].trim().isNotEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: SelectableText(
          paper.text[i],
          style: const TextStyle(height: 1.55),
        ),
      ),
    if (i < paper.photos.length) ...[
      ..._labeledPhoto(context, client, paper.photos[i], offset + i + 1),
    ],
  ],
];

class _FieldDetail extends StatefulWidget {
  const _FieldDetail({
    required this.store,
    required this.id,
    required this.openLegacy,
  });
  final _FieldStore store;
  final String id;
  final VoidCallback openLegacy;

  @override
  State<_FieldDetail> createState() => _FieldDetailState();
}

class _FieldDetailState extends State<_FieldDetail> {
  bool _busy = false;
  bool _conflict = false;
  String? _problem;

  Future<void> _edit(
    _Json report,
    _Json? entry, {
    required bool metadataOnly,
  }) async {
    final saved = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => _FieldEditor(
          store: widget.store,
          revision: widget.store.revision!,
          report: report,
          entry: entry,
          metadataOnly: metadataOnly,
        ),
      ),
    );
    if (mounted && saved != null) _notice(context, '现场记录已保存');
  }

  Future<void> _manage(_Json report, String action) async {
    if (_busy || _conflict) return;
    if (action == 'trash' &&
        !await _confirm(context, '移入回收站？', '原图不会删除，可随时从回收站恢复。', '移入回收站')) {
      return;
    }
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await widget.store.save(widget.store.revision!, {
        ..._payload(report),
        'reportAction': action,
      });
      if (!mounted) return;
      _notice(context, switch (action) {
        'archive' => '已归档',
        'trash' => '已移入回收站',
        _ => '已移回现场',
      });
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _conflict = error is EngineerApiException && error.status == 409;
        _problem = _conflict ? '档案已更新，请重新读取后再操作。' : _error(error);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reload() async {
    setState(() => _busy = true);
    try {
      await widget.store.load();
      if (mounted) {
        setState(() {
          _conflict = false;
          _problem = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _problem = _error(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: _appBar('现场记录'),
    body: SafeArea(
      top: false,
      child: ListenableBuilder(
        listenable: widget.store,
        builder: (context, _) {
          final report = widget.store.report(widget.id);
          if (report == null) return const Center(child: Text('这条记录已不存在'));
          final entries = _entries(report);
          final isField = report['mode'] == 'field';
          final loose = entries.isEmpty
              ? _loosePhotos(report)
              : const <_Photo>[];
          final canEdit = !_deleted(report) && !_busy && !_conflict;
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount: entries.length + 2,
            itemBuilder: (context, index) {
              if (index == 0) {
                final t = Tokens.of(context);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: SelectableText(
                        _title(report),
                        style: serifStyle(t),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      [
                        _str(report['date']),
                        if (_deleted(report))
                          '回收站 · 只读'
                        else if (_archived(report))
                          '已归档',
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: TextStyle(color: t.wob),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (!_deleted(report)) ...[
                          FilledButton(
                            style: FilledButton.styleFrom(minimumSize: _tap),
                            onPressed: canEdit
                                ? () => _edit(
                                    report,
                                    isField && entries.length == 1
                                        ? entries.first
                                        : null,
                                    metadataOnly:
                                        !isField || entries.length > 1,
                                  )
                                : null,
                            child: Text(
                              !isField || entries.length > 1 ? '编辑资料' : '编辑记录',
                            ),
                          ),
                          _button(
                            '生成汇报',
                            _busy
                                ? null
                                : () => Navigator.of(context).push<void>(
                                    MaterialPageRoute(
                                      builder: (_) => _FieldPreview(
                                        report: report,
                                        client: widget.store.client,
                                        openLegacy: widget.openLegacy,
                                      ),
                                    ),
                                  ),
                          ),
                        ],
                      ],
                    ),
                    if (_busy)
                      const LinearProgressIndicator(semanticsLabel: '正在更新现场记录'),
                    if (_problem case final problem?)
                      _status(context, problem, error: true),
                    if (_conflict) _button('重新读取', _busy ? null : _reload),
                    if (entries.length > 1 && isField)
                      _status(context, '这条记录原来分成多段，可逐段编辑，不会合并旧内容。'),
                    if (!isField) _status(context, '这是旧版整理记录，正文和图片请到旧版网页处理。'),
                    const SizedBox(height: 12),
                    _metadata(report),
                    for (var i = 0; i < loose.length; i++)
                      ..._labeledPhoto(
                        context,
                        widget.store.client,
                        loose[i],
                        i + 1,
                      ),
                  ],
                );
              }
              if (index <= entries.length) {
                final entry = entries[index - 1];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (entries.length > 1) ...[
                      const Divider(),
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Semantics(header: true, child: Text('第 $index 段')),
                          if (isField && canEdit)
                            _button(
                              '编辑本段',
                              () => _edit(report, entry, metadataOnly: false),
                            ),
                        ],
                      ),
                    ],
                    ..._paperView(
                      context,
                      widget.store.client,
                      _Paper(entry, report),
                    ),
                  ],
                );
              }
              return Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (_deleted(report))
                      _button(
                        '恢复到现场',
                        _busy || _conflict
                            ? null
                            : () => _manage(report, 'restore'),
                      )
                    else ...[
                      _button(
                        _archived(report) ? '移回现场' : '归档',
                        canEdit
                            ? () => _manage(
                                report,
                                _archived(report) ? 'unarchive' : 'archive',
                              )
                            : null,
                      ),
                      _button(
                        '移入回收站',
                        canEdit ? () => _manage(report, 'trash') : null,
                      ),
                    ],
                    _button('旧版网页', _busy ? null : widget.openLegacy),
                  ],
                ),
              );
            },
          );
        },
      ),
    ),
  );
}

Widget _metadata(_Json report) {
  final details = _fields.entries.where(
    (f) =>
        f.key != 'title' && f.key != 'date' && _str(report[f.key]).isNotEmpty,
  );
  if (details.isEmpty) return const SizedBox.shrink();
  return ExpansionTile(
    title: const Text('记录资料'),
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 12),
    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final item in details)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SelectableText('${item.value}：${report[item.key]}'),
        ),
    ],
  );
}

// Field attachments outlive their entry links so earlier versions can still
// show the original image. They are not current evidence when unreferenced.
List<_Photo> _loosePhotos(_Json report) => [
  if (report['mode'] != 'field')
    for (final a in _maps(report['attachments']))
      if (_str(a['file']).isNotEmpty)
        _Photo.saved(_str(a['file']), _str(a['label'])),
];

List<Widget> _labeledPhoto(
  BuildContext context,
  EngineerClient client,
  _Photo photo,
  int number,
) => [
  _photoView(
    context,
    client,
    photo,
    photo.label.isEmpty ? '现场照片 $number' : photo.label,
  ),
  Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 12),
    child: Text(
      '图 $number${photo.label.isEmpty ? '' : ' · ${photo.label}'}',
      style: TextStyle(color: Tokens.of(context).wob),
    ),
  ),
];

class _FieldPreview extends StatelessWidget {
  const _FieldPreview({
    required this.report,
    required this.client,
    required this.openLegacy,
  });
  final _Json report;
  final EngineerClient client;
  final VoidCallback openLegacy;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final papers = <(_Paper, int)>[];
    var nextOffset = 0;
    for (final entry in _entries(report)) {
      final paper = _Paper(entry, report);
      papers.add((paper, nextOffset));
      nextOffset += paper.photos.length;
    }
    final fields = [
      if (papers.isEmpty)
        for (final item in _fields.entries)
          if (item.key != 'title' &&
              item.key != 'date' &&
              _str(report[item.key]).isNotEmpty)
            '${item.value}：${report[item.key]}',
    ];
    final loose = papers.isEmpty ? _loosePhotos(report) : const <_Photo>[];
    String copyText() => [
      '【现场记录】${_title(report)}',
      if (_str(report['date']).isNotEmpty) _str(report['date']),
      for (final (paper, offset) in papers)
        for (var i = 0; i < paper.text.length; i++) ...[
          if (paper.text[i].trim().isNotEmpty) paper.text[i],
          if (i < paper.photos.length)
            '［图 ${offset + i + 1}］ ${paper.photos[i].label}'.trimRight(),
        ],
      ...fields,
      for (var i = 0; i < loose.length; i++)
        '［图 ${i + 1}］ ${loose[i].label}'.trimRight(),
    ].join('\n\n');
    return Scaffold(
      appBar: _appBar('汇报预览'),
      body: SafeArea(
        top: false,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          itemCount: 1 + papers.length,
          itemBuilder: (context, index) {
            if (index > 0) {
              final (paper, offset) = papers[index - 1];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _paperView(context, client, paper, offset: offset),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    FilledButton(
                      onPressed: () => _copy(context, copyText()),
                      style: FilledButton.styleFrom(minimumSize: _tap),
                      child: const Text('复制文字'),
                    ),
                    _button('到旧版网页导出 HTML', openLegacy),
                  ],
                ),
                _status(context, '这里可预览图文、复制文字；带图 HTML 和富文本请到旧版网页打开同一条记录导出。'),
                const Divider(),
                Semantics(
                  header: true,
                  child: SelectableText(_title(report), style: serifStyle(t)),
                ),
                if (_str(report['date']).isNotEmpty)
                  Text(_str(report['date']), style: TextStyle(color: t.wob)),
                for (final field in fields)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: SelectableText(field),
                  ),
                for (var i = 0; i < loose.length; i++)
                  ..._labeledPhoto(context, client, loose[i], i + 1),
              ],
            );
          },
        ),
      ),
    );
  }
}

bool _supportedImage(Uint8List bytes) =>
    (bytes.length >= 8 &&
        bytes[0] == 137 &&
        ascii.decode(bytes.sublist(1, 8), allowInvalid: true) ==
            'PNG\r\n\x1A\n') ||
    (bytes.length >= 3 &&
        bytes[0] == 255 &&
        bytes[1] == 216 &&
        bytes[2] == 255) ||
    (bytes.length >= 12 &&
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
        ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WEBP');

class _FieldEditor extends StatefulWidget {
  const _FieldEditor({
    required this.store,
    required this.revision,
    this.report,
    this.entry,
    this.metadataOnly = false,
  });
  final _FieldStore store;
  final int revision;
  final _Json? report;
  final _Json? entry;
  final bool metadataOnly;

  @override
  State<_FieldEditor> createState() => _FieldEditorState();
}

class _FieldEditorState extends State<_FieldEditor> {
  late final _Json _base = _payload(widget.report);
  late final Map<String, TextEditingController> _fieldsEdit = {
    for (final key in _fields.keys)
      key: TextEditingController(
        text: key == 'title' && widget.report == null ? '' : _str(_base[key]),
      ),
  };
  late final Map<String, String> _selected = {
    for (final key in _choices.keys) key: _str(_base[key]),
  };
  late final _Paper _paper = _Paper(widget.entry, widget.report);
  late final _paragraphs = _paper.text
      .map((value) => TextEditingController(text: value))
      .toList();
  late final _photos = _paper.photos.toList();
  late final _captions = _photos
      .map((photo) => TextEditingController(text: photo.label))
      .toList();
  final _retired = <TextEditingController>[];
  TextEditingController? _lastText;
  bool _dirty = false;
  bool _bodyDirty = false;
  bool _busy = false;
  bool _picking = false;
  bool _conflict = false;
  bool _leaving = false;
  String? _problem;
  bool get _blocked => _busy || _picking;

  @override
  void dispose() {
    for (final c in [
      ..._fieldsEdit.values,
      ..._paragraphs,
      ..._captions,
      ..._retired,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _change({bool body = false}) {
    if (!_dirty || (body && !_bodyDirty) || (_problem != null && !_conflict)) {
      setState(() {
        _dirty = true;
        _bodyDirty |= body;
        if (!_conflict) _problem = null;
      });
    }
  }

  Future<void> _leave() async {
    if (_blocked || _leaving) return;
    _leaving = true;
    try {
      if (!_dirty ||
          await _confirm(context, '放弃未保存内容？', '离开后，这次编辑和未上传的照片不会保留。', '放弃编辑')) {
        if (mounted) Navigator.pop(context);
      }
    } finally {
      _leaving = false;
    }
  }

  Future<void> _discardAndReload() async {
    if (_blocked || _leaving) return;
    _leaving = true;
    bool confirmed;
    try {
      confirmed = await _confirm(
        context,
        '重新读取档案？',
        '会放弃当前草稿和未上传的照片。你也可以先复制草稿文字。',
        '放弃并重新读取',
      );
    } finally {
      _leaving = false;
    }
    if (!mounted || !confirmed) return;
    setState(() => _busy = true);
    try {
      await widget.store.load();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _problem = _error(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _draftText() => [
    for (final field in _fields.entries)
      if (_fieldsEdit[field.key]!.text.isNotEmpty)
        '${field.value}：${_fieldsEdit[field.key]!.text}',
    if (!widget.metadataOnly)
      for (var i = 0; i < _paragraphs.length; i++) ...[
        _paragraphs[i].text,
        if (i < _captions.length)
          '［图 ${i + 1}］ ${_captions[i].text}'.trimRight(),
      ],
  ].join('\n\n');

  Future<void> _pick([TextEditingController? anchor]) async {
    if (_blocked || _conflict) return;
    if (_photos.length >= _maxPhotos) {
      _setProblem('每段最多 12 张图，请先移除一张。');
      return;
    }
    final at = anchor ?? _lastText ?? _paragraphs.last;
    final index = _paragraphs.indexOf(at);
    final caret = anchor == null && at.selection.isValid
        ? at.selection.end
        : at.text.length;
    FocusScope.of(context).unfocus();
    setState(() => _picking = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: true,
        withData: kIsWeb,
      );
      if (!mounted || result == null || result.files.isEmpty) return;
      if (_photos.length + result.files.length > _maxPhotos) {
        _setProblem('每段最多 12 张图，请减少选中的图片。');
        return;
      }
      final incoming = <_Photo>[];
      var total = _photos.fold(
        0,
        (sum, photo) => sum + (photo.bytes?.length ?? 0),
      );
      for (final file in result.files) {
        if (file.size > 10 * _mb) {
          _setProblem('仅支持 10 MB 以内的 PNG、JPEG 或 WebP 原图。');
          return;
        }
        if (total + file.size > 22 * _mb) {
          _setProblem('一次最多新增 22 MB 原图，请分次保存。');
          return;
        }
        // Native pickers return paths so rejected files need not be loaded into RAM.
        final bytes = file.bytes ?? await file.xFile.readAsBytes();
        if (!mounted) return;
        if (bytes.length > 10 * _mb || !_supportedImage(bytes)) {
          _setProblem('仅支持 10 MB 以内的 PNG、JPEG 或 WebP 原图。');
          return;
        }
        total += bytes.length;
        if (total > 22 * _mb) {
          _setProblem('一次最多新增 22 MB 原图，请分次保存。');
          return;
        }
        incoming.add(_Photo.fresh(bytes));
      }
      final split = caret.clamp(0, at.text.length);
      final after = at.text.substring(split);
      at.text = at.text.substring(0, split);
      final next = TextEditingController(text: after)
        ..selection = const TextSelection.collapsed(offset: 0);
      setState(() {
        _photos.insertAll(index, incoming);
        _captions.insertAll(
          index,
          incoming.map((_) => TextEditingController()),
        );
        _paragraphs.insertAll(index + 1, [
          for (var i = 1; i < incoming.length; i++) TextEditingController(),
          next,
        ]);
        _lastText = next;
      });
      _change(body: true);
    } catch (_) {
      if (mounted) _setProblem('打不开图片选择器，请稍后再试。');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _remove(int index) {
    final before = _paragraphs[index];
    final after = _paragraphs[index + 1];
    if (identical(_lastText, after)) _lastText = before;
    final offset = before.text.length;
    before.value = TextEditingValue(
      text: before.text + after.text,
      selection: TextSelection.collapsed(offset: offset),
    );
    setState(() {
      _retired.add(_paragraphs.removeAt(index + 1));
      _retired.add(_captions.removeAt(index));
      _photos.removeAt(index);
    });
    _change(body: true);
  }

  void _setProblem(String problem) => setState(() => _problem = problem);

  // The API keeps existing links first and appends newly uploaded files. The
  // numbered markers refer to that API order, not the visible order on paper.
  bool _entryPayload(_Json payload) {
    final saved = <String>{
      for (final photo in _photos)
        if (photo.file case final file?) file,
    }.toList();
    if (saved.length + _photos.where((p) => p.bytes != null).length >
        _maxPhotos) {
      _setProblem('每段最多 12 张图，请移除多余的图片。');
      return false;
    }
    final text = StringBuffer();
    final additions = <_Json>[];
    final labels = <String, String>{};
    var hasText = false;
    for (var i = 0; i < _paragraphs.length; i++) {
      final plain = _readable(_paragraphs[i].text);
      text.write(plain);
      hasText |= plain.trim().isNotEmpty;
      if (i >= _photos.length) continue;
      final photo = _photos[i];
      final caption = _captions[i].text.trim();
      if (caption.runes.length > 200) {
        _setProblem('图注最多 200 字，请缩短图 ${i + 1} 的图注。');
        return false;
      }
      final file = photo.file;
      final int ordinal;
      if (file != null) {
        ordinal = saved.indexOf(file);
        // Repeated links share one server-side caption. Preserve the first.
        labels.putIfAbsent(file, () => caption);
      } else {
        ordinal = saved.length + additions.length;
        additions.add({'data': base64Encode(photo.bytes!), 'label': caption});
      }
      text.write('$_mark${String.fromCharCode(_indexBase + ordinal)}');
    }
    final value = text.toString();
    if ((!hasText && _photos.isEmpty) || value.runes.length > _maxChars) {
      _setProblem(
        hasText || _photos.isNotEmpty
            ? '每段正文和图片标记合计最多 20000 字，请缩短后再保存。'
            : '请写一句正文，或添加照片。',
      );
      return false;
    }
    final entry = widget.entry;
    if (entry == null) {
      payload['newEntry'] = {'kind': '现场事实', 'text': value};
    } else {
      payload['entryChange'] = {
        'action': 'update',
        'id': _id(entry),
        'text': value,
        'kind': _str(entry['kind']).isEmpty ? '自动归类' : entry['kind'],
        'images': saved,
        'imageLabels': labels,
      };
    }
    if (additions.isNotEmpty) payload['newAttachments'] = additions;
    return true;
  }

  Future<void> _save() async {
    if (_blocked || _conflict) return;
    final payload = <String, dynamic>{..._base, ..._selected};
    for (final item in _fieldsEdit.entries) {
      final value = item.value.text;
      if (value.runes.length > (item.key == 'title' ? 200 : _maxChars)) {
        _setProblem('${_fields[item.key]}超过长度限制，请缩短后再保存。');
        return;
      }
      payload[item.key] = value;
    }
    if (_str(payload['title']).trim().isEmpty) payload['title'] = '无题';
    if (_str(payload['date']).trim().isEmpty) payload['date'] = _today();
    if (!widget.metadataOnly &&
        (_bodyDirty || widget.entry == null) &&
        !_entryPayload(payload)) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final saved = await widget.store.save(widget.revision, payload);
      if (mounted) Navigator.pop(context, _id(saved));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _conflict = error is EngineerApiException && error.status == 409;
        _problem = _conflict ? '别处更新了档案，本次没有写入。当前草稿仍保留。' : _error(error);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String key, {int lines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: _fieldsEdit[key],
      readOnly: _blocked,
      minLines: lines,
      maxLines: key == 'date' ? 1 : null,
      keyboardType: key == 'date'
          ? TextInputType.datetime
          : TextInputType.multiline,
      decoration: InputDecoration(
        labelText: _fields[key],
        hintText: key == 'date' ? 'YYYY-MM-DD' : null,
        border: const OutlineInputBorder(),
      ),
      onChanged: (_) => _change(),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope<String>(
    canPop: !_dirty && !_blocked,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      appBar: _appBar(
        widget.metadataOnly
            ? '编辑资料'
            : widget.report == null
            ? '新建现场记录'
            : '编辑现场记录',
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (_problem case final problem?)
              _status(context, problem, error: true),
            if (_conflict)
              Wrap(
                spacing: 8,
                children: [
                  _button(
                    '复制草稿文字',
                    _blocked ? null : () => _copy(context, _draftText()),
                  ),
                  _button('重新读取', _blocked ? null : _discardAndReload),
                ],
              ),
            _field('title'),
            _field('date'),
            if (!widget.metadataOnly) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: _button(
                  _picking ? '正在选图…' : '插入照片',
                  _blocked || _conflict ? null : _pick,
                ),
              ),
              for (var i = 0; i < _paragraphs.length; i++) ...[
                _paragraphField(_paragraphs[i], i),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _button(
                    _photos.isEmpty ? '在正文末尾插图' : '在文字段 ${i + 1} 后插图',
                    _blocked || _conflict ? null : () => _pick(_paragraphs[i]),
                  ),
                ),
                if (i < _photos.length) ...[
                  const SizedBox(height: 8),
                  _photoView(
                    context,
                    widget.store.client,
                    _photos[i],
                    '现场照片 ${i + 1}',
                  ),
                  TextField(
                    key: ObjectKey(_captions[i]),
                    controller: _captions[i],
                    readOnly: _blocked,
                    decoration: InputDecoration(labelText: '图 ${i + 1} 图注（选填）'),
                    minLines: 1,
                    maxLines: null,
                    onChanged: (_) => _change(body: true),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: _button(
                      '移除图 ${i + 1}',
                      _blocked ? null : () => _remove(i),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 8),
            ],
            ExpansionTile(
              title: const Text('设备、工序及其他资料'),
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: widget.metadataOnly,
              maintainState: true,
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final field in _fields.keys)
                  if (field != 'title' && field != 'date')
                    _field(
                      field,
                      lines:
                          const {
                            'summary',
                            'facts',
                            'judgment',
                            'validation',
                            'action',
                            'help',
                            'exclusions',
                          }.contains(field)
                          ? 3
                          : 1,
                    ),
                for (final item in _choices.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: DropdownButtonFormField<String>(
                      initialValue: _selected[item.key],
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: item.value.$1,
                        border: const OutlineInputBorder(),
                      ),
                      items: [
                        for (final option in item.value.$2)
                          DropdownMenuItem(
                            value: option,
                            child: Text(
                              option,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _blocked
                          ? null
                          : (value) {
                              if (value == null) return;
                              _selected[item.key] = value;
                              _change();
                            },
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_problem != null)
                _status(
                  context,
                  _conflict ? '发生版本冲突，请回到顶部处理。' : '未保存，请查看页面顶部提示。',
                  error: true,
                ),
              FilledButton(
                onPressed: _blocked || _conflict ? null : _save,
                style: FilledButton.styleFrom(minimumSize: _tap),
                child: Text(_busy ? '处理中…' : '保存记录'),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _paragraphField(TextEditingController c, int index) => TextField(
    key: ObjectKey(c),
    controller: c,
    readOnly: _blocked,
    onTap: () => _lastText = c,
    onChanged: (_) {
      _lastText = c;
      _change(body: true);
    },
    minLines: _photos.isEmpty ? 8 : 2,
    maxLines: null,
    keyboardType: TextInputType.multiline,
    textCapitalization: TextCapitalization.sentences,
    decoration: InputDecoration(
      labelText: _photos.isEmpty ? '正文' : '正文 · 第 ${index + 1} 段',
      alignLabelWithHint: true,
      border: const OutlineInputBorder(),
    ),
  );
}
