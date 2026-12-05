part of 'records.dart';

typedef _Json = Map<String, dynamic>;

String _str(Object? value) => value is String ? value : '';
_Json _map(Object? value) => value is _Json ? value : <String, dynamic>{};
Iterable<_Json> _objects(Object? value) =>
    value is List ? value.whereType<_Json>() : const Iterable.empty();
List<String> _strings(Object? value) =>
    value is List ? value.whereType<String>().toList() : const [];
String _message(Object e) => e is EngineerApiException
    ? e.message
    : e is FormatException
    ? e.message
    : '暂时无法连接档案服务，请稍后重试。';
String _day(Object? value) {
  final raw = _str(value);
  final date = DateTime.tryParse(raw)?.toLocal();
  if (date == null) return '';
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

class _Field {
  const _Field(
    this.key,
    this.label,
    this.limit, {
    this.single = false,
    this.hint = '',
    this.group = '',
  });
  final String key, label, hint, group;
  final int limit;
  final bool single;
  String get path => group.isEmpty ? key : '$group.$key';
}

class _Group {
  const _Group(this.label, this.fields, {this.note = ''});
  final String label, note;
  final List<_Field> fields;
}

const _learningBody = [
  'understanding',
  'explanation',
  'evidence',
  'questions',
  'nextStep',
  'handoff',
];

enum _Archive {
  learning(
    'learning',
    'notes',
    'note',
    '学习笔记',
    '笔记目录',
    '笔记',
    '新建笔记',
    '还没有学习笔记。写下想理解的原理、适用边界和疑问。',
    ['待确认', '能解释', '能应用', '已验证'],
  ),
  process(
    'process',
    'cases',
    'case',
    '制程分析',
    '分析案例',
    '案例',
    '新建案例',
    '还没有制程案例。可以先记录现象，再补上判断和验证。',
    ['进行中', '待验证', '已验证', '已关闭'],
  ),
  questions(
    'questions',
    'questions',
    'question',
    '疑问簿',
    '疑问目录',
    '疑问',
    '新建疑问',
    '还没有疑问。遇到暂时答不上来的问题，先记一句。',
    ['待验证', '验证中', '已解决', '搁置'],
  );

  const _Archive(
    this.slug,
    this.listKey,
    this.objectKey,
    this.title,
    this.listTitle,
    this.itemName,
    this.newLabel,
    this.empty,
    this.fallbackStatuses,
  );
  final String slug,
      listKey,
      objectKey,
      title,
      listTitle,
      itemName,
      newLabel,
      empty;
  final List<String> fallbackStatuses;

  String get path => '/api/engineer/$slug';
  bool get canDelete => this != learning;

  List<String> statuses(_Json snapshot) {
    final list = _strings(
      this == process
          ? _map(snapshot['schema'])['statuses']
          : snapshot['statuses'],
    );
    return list.isEmpty ? fallbackStatuses : list.toSet().toList();
  }

  List<String> confidence(_Json snapshot) {
    final list = _strings(_map(snapshot['schema'])['confidence']);
    return list.isEmpty ? const ['未定', '低', '中', '高'] : list.toSet().toList();
  }

  List<_Group> groups(_Json snapshot) => switch (this) {
    learning => const [
      _Group('笔记正文', [
        _Field('title', '学习主题', 200, single: true),
        _Field('topic', '工序 / 分类', 100, single: true),
        _Field('source', '来源与原始资料', 300, hint: '名称、版本、资料链接或原图位置'),
        _Field('understanding', '我的理解', 20000, hint: '用自己的话解释'),
        _Field('explanation', '原理与因果 / Agent 补充', 20000),
        _Field('boundary', '应用边界', 2000),
        _Field('questions', '尚存疑问', 2000),
      ]),
      _Group('理解档案', [
        _Field('evidence', '验证证据', 4000),
      ], note: '离开「待确认」前，请填写验证证据。'),
      _Group('会话接续', [
        _Field('nextStep', '下一步', 2000),
        _Field('handoff', '会话断点', 2000),
      ]),
    ],
    process => [
      _Group('案例内容', [
        const _Field('title', '案例标题', 200, single: true),
        ..._caseFields(snapshot),
      ]),
    ],
    questions => const [
      _Group('待验证的问题', [
        _Field('title', '疑问标题', 200, single: true),
        _Field('detail', '疑问详情', 4000),
        _Field('verify', '验证思路', 2000),
      ]),
      _Group('结论与证据', [
        _Field('answer', '结论', 4000),
        _Field('evidence', '证据', 4000),
      ], note: '标记「已解决」前，请填写结论。'),
    ],
  };
}

Future<_Json> _getArchive(EngineerClient client, _Archive kind) async {
  final data = await client.get(kind.path);
  if (data['revision'] is! int || data[kind.listKey] is! List) {
    throw const FormatException('服务器返回的档案不完整，未开放写入。');
  }
  return data;
}

_Field? _schemaField(_Json raw, {String group = ''}) {
  final key = _str(raw['key']);
  final label = _str(raw['label']);
  if (key.isEmpty || label.isEmpty) return null;
  return _Field(
    key,
    label,
    20000,
    hint: _str(raw['placeholder']),
    group: group,
  );
}

List<_Field> _caseFields(_Json snapshot) =>
    _objects(_map(snapshot['schema'])['caseFields'])
        .map((f) => _schemaField(f))
        .whereType<_Field>()
        .toList();

List<_Group> _baselineGroups(_Json snapshot) => [
  for (final group in _objects(_map(snapshot['schema'])['baseline']))
    if (_str(group['key']).isNotEmpty)
      _Group(
        _str(group['title']),
        _objects(group['fields'])
            .map((field) => _schemaField(field, group: _str(group['key'])))
            .whereType<_Field>()
            .toList(),
        note: _str(group['note']),
      ),
].where((g) => g.fields.isNotEmpty).toList();

enum _LinkKind {
  report('report', '/api/engineer/reports', 'reports', '现场记录'),
  note('note', '/api/engineer/learning', 'notes', '学习笔记'),
  caseEntry('case', '/api/engineer/process', 'cases', '制程案例');

  const _LinkKind(this.type, this.path, this.listKey, this.label);
  final String type, path, listKey, label;
}

typedef _Link = ({_LinkKind kind, String id});

_Link? _readLink(Object? raw) {
  final obj = _map(raw);
  final id = _str(obj['id']);
  for (final kind in _LinkKind.values) {
    if (obj['kind'] == kind.type && id.isNotEmpty) return (kind: kind, id: id);
  }
  return null;
}

_Json _writeLink(_Link link) => {'kind': link.kind.type, 'id': link.id};

final _questionId = RegExp(r'^[0-9a-f]{32}$');

bool _equal(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

Future<bool> _confirm(
  BuildContext context,
  String title,
  String text,
  String label,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        scrollable: true,
        actions: [
          TextButton(
            style: _buttonSize,
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: _buttonSize,
            onPressed: () => Navigator.pop(context, true),
            child: Text(label),
          ),
        ],
      ),
    ) ??
    false;
