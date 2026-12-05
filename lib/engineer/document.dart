import 'dart:typed_data';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

import 'client.dart';

/// Read-only native view of a legacy engineering document. The original page
/// is opened only in response to the caller-provided explicit action.
class EngineerDocumentPage extends StatefulWidget {
  const EngineerDocumentPage({
    required this.client,
    required this.title,
    required this.path,
    required this.openLegacy,
    super.key,
  });

  final EngineerClient client;
  final String title;
  final String path;
  final VoidCallback openLegacy;

  @override
  State<EngineerDocumentPage> createState() => _EngineerDocumentPageState();
}

class _EngineerDocumentPageState extends State<EngineerDocumentPage> {
  late Future<(Uri, dom.Element?)> _document;

  @override
  void initState() {
    super.initState();
    _document = _load();
  }

  @override
  void didUpdateWidget(covariant EngineerDocumentPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path || oldWidget.client != widget.client) {
      _document = _load();
    }
  }

  Future<(Uri, dom.Element?)> _load() async {
    final client = widget.client;
    final path = widget.path;
    final address = client.url(path);
    final parsed = html.parse(await client.getDocument(path));
    // Remove non-document subtrees before selecting the reading root. In
    // particular a hidden/template <main> must not take precedence over body.
    for (final element in parsed.querySelectorAll(
      'script, style, noscript, template, iframe, object, embed, svg, canvas, '
      'form, input, select, textarea, button, video, audio, nav, '
      '[hidden], [inert], [aria-hidden="true"], [role="toolbar"], '
      '.toc, .toolbar, .card-bar, #card-bar',
    )) {
      element.remove();
    }
    return (address, parsed.querySelector('main') ?? parsed.body);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('工程文档'),
        actions: [
          IconButton(
            tooltip: '打开原网页',
            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: widget.openLegacy,
            icon: const Icon(Icons.open_in_new),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: FutureBuilder<(Uri, dom.Element?)>(
              future: _document,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return _notice(context, '正在读取原件…', loading: true);
                }
                if (!snapshot.hasData) {
                  return _notice(context, '无法读取原件。请重试，或打开原网页核对。', retry: true);
                }
                final (address, root) = snapshot.requireData;
                final reader = _Reader(context, address, widget.client);
                final blocks = reader.flow(root?.nodes ?? const []);
                if (blocks.isEmpty) {
                  return _notice(context, '未找到可在 App 内阅读的正文，请打开原网页。');
                }
                if (root?.querySelector('h1')?.text.trim().isNotEmpty != true) {
                  blocks.insert(0, reader.title(widget.title));
                }
                return SelectionArea(
                  key: ValueKey(_document),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                    itemCount: blocks.length,
                    itemBuilder: (context, i) => Padding(
                      padding: EdgeInsets.only(
                        bottom: i == blocks.length - 1 ? 0 : 12,
                      ),
                      child: blocks[i],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _notice(
    BuildContext context,
    String message, {
    bool loading = false,
    bool retry = false,
  }) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Semantics(
        header: true,
        child: Text(
          widget.title,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      const SizedBox(height: 16),
      if (loading) ...[
        const LinearProgressIndicator(),
        const SizedBox(height: 12),
      ],
      Semantics(liveRegion: true, child: Text(message)),
      if (retry)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            style: _textAction,
            onPressed: () {
              final request = _load();
              setState(() {
                _document = request;
              });
            },
            child: const Text('重试'),
          ),
        ),
    ],
  );
}

final _textAction = TextButton.styleFrom(minimumSize: const Size(48, 48));
final _htmlSpace = RegExp(r'[\t\n\f\r ]+');
final _heading = RegExp(r'^h[1-6]$');
const _inlineTags = {
  'span',
  'strong',
  'b',
  'em',
  'i',
  'mark',
  'u',
  's',
  'del',
  'code',
  'kbd',
  'small',
  'sub',
  'sup',
  'time',
  'abbr',
  'cite',
  'var',
  'samp',
  'br',
  'wbr',
};

class _Reader {
  _Reader(this.context, this.address, this.client) : theme = Theme.of(context);

  final BuildContext context;
  final Uri address;
  final EngineerClient client;
  final ThemeData theme;
  ColorScheme get colors => theme.colorScheme;
  TextStyle get _body => (theme.textTheme.bodyLarge ?? const TextStyle())
      .copyWith(height: 1.55, color: colors.onSurface);
  TextStyle get _detail => (theme.textTheme.bodyMedium ?? _body).copyWith(
    height: 1.5,
    color: colors.onSurfaceVariant,
  );

  bool _inline(dom.Node node) =>
      node is dom.Text ||
      (node is dom.Element &&
          _inlineTags.contains(node.localName) &&
          !node.classes.contains('w') &&
          node.nodes.every(_inline));

  List<Widget> flow(Iterable<dom.Node> nodes, {TextStyle? style}) {
    final blocks = <Widget>[];
    final run = <dom.Node>[];
    void flush() {
      final text = _rich(run, style ?? _body);
      if (text != null) blocks.add(text);
      run.clear();
    }

    for (final node in nodes) {
      if (_inline(node)) {
        run.add(node);
      } else if (node is dom.Element) {
        flush();
        blocks.addAll(_block(node, style));
      }
    }
    flush();
    return blocks;
  }

  Widget title(String value) => Semantics(
    header: true,
    child: Text(value, style: theme.textTheme.headlineSmall),
  );

  List<Widget> _block(dom.Element element, TextStyle? inherited) {
    final tag = element.localName ?? '';
    final classes = element.classes;
    if (tag == 'img') return [_photo(element)];
    if (tag == 'a') return _anchor(element, inherited);
    if (tag == 'table') return _table(element);
    if (tag == 'ol' || tag == 'ul') return _list(element, inherited);
    if (tag == 'hr') return [const Divider(height: 16)];
    if (classes.contains('sec-head') ||
        _heading.hasMatch(tag) ||
        tag == 'summary') {
      final isTitle = tag == 'h1';
      final headingStyle =
          (isTitle
              ? theme.textTheme.headlineSmall
              : tag == 'h2' || classes.contains('sec-head')
              ? theme.textTheme.titleLarge
              : theme.textTheme.titleMedium) ??
          _body;
      final nodes = classes.contains('sec-head')
          ? <dom.Node>[
              for (final child in element.children) ...[
                if (child.classes.contains('sec-num')) ...[
                  child,
                  dom.Text('  '),
                ] else
                  ...child.nodes,
              ],
            ]
          : element.nodes;
      final text = _rich(nodes, headingStyle.copyWith(height: 1.3));
      if (text == null) return [];
      return [
        Padding(
          padding: EdgeInsets.only(top: isTitle ? 0 : 12),
          child: Semantics(header: true, child: text),
        ),
      ];
    }
    if (tag == 'pre' || classes.contains('card-box')) {
      final text = _rich(element.nodes, _body, preserveWhitespace: true);
      return [if (text != null) _panel(text, colors.surfaceContainerLow)];
    }
    if (tag == 'blockquote' ||
        classes.contains('claim') ||
        classes.contains('note')) {
      final prominent = tag == 'blockquote' || classes.contains('claim');
      final blocks = flow(
        element.nodes,
        style: prominent
            ? _body.copyWith(color: colors.onPrimaryContainer)
            : _body,
      );
      return [
        if (blocks.isNotEmpty)
          _panel(
            _column(blocks),
            prominent ? colors.primaryContainer : colors.surfaceContainerLow,
          ),
      ];
    }
    if (classes.contains('meta')) {
      return [
        _column([
          for (final child in element.children)
            ...flow(child.nodes, style: _detail),
        ], gap: 4),
      ];
    }
    if (classes.contains('kicker')) {
      final parts = element.children.where(
        (child) => child.text.trim().isNotEmpty,
      );
      final label = parts.length > 1
          ? parts.map((child) => child.text.trim()).join(' · ')
          : element.text.trim();
      return [
        if (label.isNotEmpty)
          Text(label, style: _detail.copyWith(fontWeight: FontWeight.w600)),
      ];
    }
    if (tag == 'footer') {
      return [
        const Divider(height: 16),
        ...flow(element.nodes, style: _detail),
      ];
    }
    if (classes.contains('step') && element.children.length == 2) {
      final label = element.children.first.text.trim();
      return [
        _marked(label, flow(element.children.last.nodes, style: inherited)),
      ];
    }
    if (classes.contains('exp-h')) {
      final nodes = <dom.Node>[];
      for (final child in element.children) {
        if (nodes.isNotEmpty) nodes.add(dom.Text('  '));
        nodes.add(child);
      }
      return flow(nodes, style: inherited);
    }
    if (tag == 'dt') {
      return flow(
        element.nodes,
        style: _body.copyWith(fontWeight: FontWeight.w600),
      );
    }
    if (tag == 'dd') {
      final blocks = flow(element.nodes, style: inherited);
      return [
        if (blocks.isNotEmpty)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 16),
            child: _column(blocks),
          ),
      ];
    }
    return flow(
      element.nodes,
      style:
          tag == 'figcaption' ||
              classes.contains('src') ||
              classes.contains('w')
          ? _detail
          : inherited,
    );
  }

  Widget _panel(Widget child, Color color) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );

  Widget _column(List<Widget> blocks, {double gap = 8}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: gap,
    children: blocks,
  );

  Widget _marked(String marker, List<Widget> blocks) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: Text(
          marker,
          style: _body.copyWith(color: colors.onSurfaceVariant),
        ),
      ),
      Expanded(child: _column(blocks, gap: 4)),
    ],
  );

  List<Widget> _list(dom.Element element, TextStyle? style) {
    final items = element.children
        .where((item) => item.localName == 'li')
        .toList();
    final ordered = element.localName == 'ol';
    final reversed = ordered && element.attributes.containsKey('reversed');
    var number =
        int.tryParse(element.attributes['start'] ?? '') ??
        (reversed ? items.length : 1);
    final rows = <Widget>[];
    for (final item in items) {
      final content = flow(item.nodes, style: style);
      number = int.tryParse(item.attributes['value'] ?? '') ?? number;
      if (content.isNotEmpty)
        rows.add(_marked(ordered ? '$number.' : '•', content));
      number += reversed ? -1 : 1;
    }
    return [if (rows.isNotEmpty) _column(rows)];
  }

  Widget? _rich(
    Iterable<dom.Node> nodes,
    TextStyle base, {
    bool preserveWhitespace = false,
  }) {
    final parts = <TextSpan>[];
    const style = TextStyle();
    var pendingSpace = false;
    var atLineStart = true;
    void visit(dom.Node node, TextStyle current) {
      if (node is dom.Text) {
        if (preserveWhitespace) {
          parts.add(TextSpan(text: node.data, style: current));
          return;
        }
        final text = node.data.replaceAll(_htmlSpace, ' ');
        final content = text.startsWith(' ') ? text.substring(1) : text;
        final trailing = content.endsWith(' ');
        final trimmed = trailing
            ? content.substring(0, content.length - 1)
            : content;
        if (trimmed.isEmpty) {
          if (text.isNotEmpty && !atLineStart) pendingSpace = true;
          return;
        }
        parts.add(
          TextSpan(
            text:
                '${!atLineStart && (pendingSpace || text.startsWith(' ')) ? ' ' : ''}$trimmed',
            style: current,
          ),
        );
        pendingSpace = trailing;
        atLineStart = false;
      } else if (node is dom.Element) {
        final name = node.localName;
        if (name == 'br' || name == 'wbr') {
          parts.add(TextSpan(text: name == 'br' ? '\n' : '\u200b'));
          if (name == 'br') {
            atLineStart = true;
            pendingSpace = false;
          }
          return;
        }
        final next = switch (name) {
          'b' || 'strong' => current.copyWith(fontWeight: FontWeight.w700),
          'em' ||
          'i' ||
          'cite' => current.copyWith(fontStyle: FontStyle.italic),
          'u' => current.copyWith(decoration: TextDecoration.underline),
          's' ||
          'del' => current.copyWith(decoration: TextDecoration.lineThrough),
          'code' ||
          'kbd' ||
          'samp' => current.copyWith(fontFamily: 'monospace'),
          'sub' => current.copyWith(
            fontFeatures: const [FontFeature.subscripts()],
          ),
          'sup' => current.copyWith(
            fontFeatures: const [FontFeature.superscripts()],
          ),
          _ when node.classes.contains('mono') => current.copyWith(
            fontFamily: 'monospace',
          ),
          _ when node.classes.contains('q') => current.copyWith(
            fontWeight: FontWeight.w600,
          ),
          _ => current,
        };
        for (final child in node.nodes) {
          visit(child, next);
        }
      }
    }

    for (final node in nodes) {
      visit(node, style);
    }
    if (!parts.any((part) => part.text!.trim().isNotEmpty)) return null;
    return Text.rich(TextSpan(children: parts), style: base);
  }

  List<Widget> _table(dom.Element table) {
    final rows = <List<dom.Element>>[];
    for (final group in table.children) {
      final elements = switch (group.localName) {
        'thead' || 'tbody' || 'tfoot' => group.children,
        'tr' => [group],
        _ => const <dom.Element>[],
      };
      for (final row in elements) {
        if (row.localName != 'tr') continue;
        final cells = row.children
            .where((cell) => cell.localName == 'td' || cell.localName == 'th')
            .toList();
        if (cells.isNotEmpty) rows.add(cells);
      }
    }
    final caption = table.children
        .where((el) => el.localName == 'caption')
        .firstOrNull;
    final captions = caption == null
        ? <Widget>[]
        : flow(caption.nodes, style: _detail);
    if (rows.isEmpty) return captions;
    // Do not imply incorrect cell-to-column relationships for merged tables.
    if (rows
        .expand((row) => row)
        .any(
          (cell) =>
              (cell.attributes['colspan'] ?? '1') != '1' ||
              (cell.attributes['rowspan'] ?? '1') != '1',
        )) {
      return [...captions, Text('这张表含合并单元格，请在原网页查看。', style: _detail)];
    }
    final columns = rows.fold<int>(
      0,
      (max, row) => row.length > max ? row.length : max,
    );
    return [
      ...captions,
      LayoutBuilder(
        builder: (context, constraints) {
          final columnWidth = MediaQuery.textScalerOf(context)
              .scale(112)
              .clamp(112.0, 208.0);
          final width = (columnWidth * columns)
              .clamp(constraints.maxWidth, double.infinity)
              .toDouble();
          final content = SizedBox(
            width: width,
            child: Table(
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              border: TableBorder.all(
                color: colors.outlineVariant,
                borderRadius: BorderRadius.circular(8),
              ),
              children: [
                for (final (index, row) in rows.indexed)
                  TableRow(
                    decoration: BoxDecoration(
                      color: index.isEven ? colors.surfaceContainerLow : null,
                    ),
                    children: [
                      for (var i = 0; i < columns; i++)
                        if (i >= row.length)
                          const SizedBox.shrink()
                        else
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Semantics(
                              header: row[i].localName == 'th',
                              child: _column(
                                flow(
                                  row[i].nodes,
                                  style: _detail.copyWith(
                                    color: colors.onSurface,
                                    fontWeight: row[i].localName == 'th'
                                        ? FontWeight.w700
                                        : null,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
              ],
            ),
          );
          return width <= constraints.maxWidth
              ? content
              : _column([
                  Text('横向滚动查看完整表格', style: _detail),
                  _HorizontalTable(child: content),
                ], gap: 4);
        },
      ),
    ];
  }

  Uri? _link(String? raw) {
    final value = raw?.trim();
    if (value == null ||
        value.isEmpty ||
        value.startsWith('#') ||
        value.contains('\\'))
      return null;
    final reference = Uri.tryParse(value);
    if (reference == null) return null;
    final uri = address.resolveUri(reference);
    if (!const {'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty)
      return null;
    return uri;
  }

  List<Widget> _anchor(dom.Element element, TextStyle? style) {
    final target = _link(element.attributes['href']);
    final content = flow(element.nodes, style: style);
    if (target == null) return content;
    final images = element.querySelectorAll('img');
    if (images.isNotEmpty) {
      if (images.any(
        (image) =>
            _link(image.attributes['src']) == target &&
            target.origin == address.origin,
      )) {
        return content; // The photo already provides its own native zoom action.
      }
      return [...content, _linkButton('查看原图地址', target)];
    }
    final label = element.text.replaceAll(_htmlSpace, ' ').trim();
    return [_linkButton(label.isEmpty ? '查看来源链接' : label, target)];
  }

  Widget _linkButton(String label, Uri target) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton(
      style: _textAction,
      onPressed: () => showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(label),
          content: SelectableText(target.toString()),
          scrollable: true,
          actions: [
            TextButton(
              style: _textAction,
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('关闭'),
            ),
            TextButton(
              style: _textAction,
              onPressed: () async {
                try {
                  await Clipboard.setData(
                    ClipboardData(text: target.toString()),
                  );
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('已复制链接')));
                  }
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('无法复制链接，请手动选取地址。')),
                    );
                  }
                }
              },
              child: const Text('复制链接'),
            ),
          ],
        ),
      ),
      child: Text(label),
    ),
  );

  Widget _photo(dom.Element element) {
    final address = _link(element.attributes['src']);
    final alt = element.attributes['alt']?.trim() ?? '';
    if (address == null || address.origin != this.address.origin) {
      return Text(
        alt.isEmpty ? '此图片不在原件同源服务内，未加载。' : '$alt（图片未加载）',
        style: _detail,
      );
    }
    return _DocumentPhoto(address: address, client: client, alt: alt);
  }
}

class _HorizontalTable extends StatefulWidget {
  const _HorizontalTable({required this.child});

  final Widget child;

  @override
  State<_HorizontalTable> createState() => _HorizontalTableState();
}

class _HorizontalTableState extends State<_HorizontalTable> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: _controller,
    thumbVisibility: true,
    child: SingleChildScrollView(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(bottom: 8),
      child: widget.child,
    ),
  );
}

class _DocumentPhoto extends StatefulWidget {
  const _DocumentPhoto({
    required this.address,
    required this.client,
    required this.alt,
  });

  final Uri address;
  final EngineerClient client;
  final String alt;

  @override
  State<_DocumentPhoto> createState() => _DocumentPhotoState();
}

class _DocumentPhotoState extends State<_DocumentPhoto> {
  late Future<Uint8List> _image;

  @override
  void initState() {
    super.initState();
    _image = _read();
  }

  @override
  void didUpdateWidget(covariant _DocumentPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.address != widget.address ||
        oldWidget.client != widget.client) {
      _image = _read();
    }
  }

  Future<Uint8List> _read() async {
    final transport = http.Client();
    const timeout = Duration(seconds: 15);
    try {
      // Image.network can follow redirects. Do not let the document's request
      // (including authenticated headers) travel beyond the checked origin.
      final request = http.Request('GET', widget.address)
        ..followRedirects = false
        ..headers.addAll({
          ...widget.client.headers,
          'Accept': 'image/jpeg, image/png, image/webp',
        });
      final response = await transport.send(request).timeout(timeout);
      final contentType = response.headers['content-type']
          ?.split(';')
          .first
          .trim()
          .toLowerCase();
      if (response.statusCode != 200 ||
          !const {
            'image/jpeg',
            'image/png',
            'image/webp',
          }.contains(contentType)) {
        throw const FormatException('不支持的图片响应');
      }
      const limit = 20 * 1024 * 1024;
      if ((response.contentLength ?? 0) > limit)
        throw const FormatException('图片过大');
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(timeout)) {
        if (bytes.length + chunk.length > limit)
          throw const FormatException('图片过大');
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    } finally {
      transport.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.alt.isEmpty ? '来源照片' : widget.alt;
    final palette = Theme.of(context).colorScheme;
    Widget unavailable() => Text('$label暂时无法显示，可在原网页查看。');
    return FutureBuilder<Uint8List>(
      future: _image,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Semantics(liveRegion: true, child: Text('正在读取图片… $label'));
        }
        final bytes = snapshot.data;
        if (bytes == null) return unavailable();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              constraints: const BoxConstraints(maxHeight: 380),
              decoration: BoxDecoration(
                color: palette.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                cacheWidth: 1280,
                semanticLabel: label,
                errorBuilder: (_, _, _) => Padding(
                  padding: const EdgeInsets.all(12),
                  child: unavailable(),
                ),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: _textAction,
                icon: const Icon(Icons.zoom_in),
                label: const Text('放大查看'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => Dialog.fullscreen(
                    child: Scaffold(
                      appBar: AppBar(
                        title: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        leading: const CloseButton(),
                      ),
                      body: SafeArea(
                        top: false,
                        child: Center(
                          child: InteractiveViewer(
                            maxScale: 5,
                            child: Image.memory(
                              bytes,
                              fit: BoxFit.contain,
                              cacheWidth: 3200,
                              semanticLabel: label,
                              errorBuilder: (_, _, _) => unavailable(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
