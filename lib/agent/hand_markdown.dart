import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markdown/markdown.dart' as md;

/// 把模型写回来的 markdown 排成手帐能看的样子。
///
/// 只做「会出现在小助手回答里」的那几种：段落、标题、引用、列表、代码块、
/// 表格、分割线，加粗斜体删行内代码链接。不认识的 tag 当普通文字排，
/// 流式出字的时候半截语法也不会崩，最多是这几帧看起来平一点。
class HandMarkdown extends StatelessWidget {
  const HandMarkdown({
    super.key,
    required this.text,
    required this.base,
    required this.serif,
    required this.accent,
    required this.muted,
    required this.codeBg,
    required this.rule,
    this.menuBuilder,
  });

  final String text;

  /// 正文的字体（助手是衬线）。
  final TextStyle base;

  /// 标题用的字体（比正文重一档）。
  final TextStyle serif;
  final Color accent;
  final Color muted;
  final Color codeBg;
  final Color rule;
  final EditableTextContextMenuBuilder? menuBuilder;

  /// 测试机（flutter test 的无头渲染）没有等宽族，直接点名 monospace 会
  /// 落到 .notdef 上一排实心方块，所以只在真机上用等宽。
  static final String? _monoFamily =
      Platform.environment.containsKey('FLUTTER_TEST') ? null : 'monospace';

  /// 测试机、国产 ROM 上不一定装了等宽族：给一串退路，最后落到系统无衬线，
  /// 免得代码块里的数字变成一排实心方块。
  static const _monoFallback = <String>[
    'monospace',
    'Menlo',
    'Courier New',
    'Droid Sans Mono',
    'Noto Sans Mono',
    'Noto Sans CJK SC',
    'Noto Sans SC',
    'sans-serif',
  ];

  @override
  Widget build(BuildContext context) {
    if (text.trim().isEmpty) return const SizedBox.shrink();
    final blocks = <Widget>[];
    for (final segment in _splitDisplayMath(text)) {
      if (segment.tex != null) {
        blocks.add(_mathBlock(segment.tex!, base));
        continue;
      }
      final src = segment.text?.trim() ?? '';
      if (src.isEmpty) continue;
      final nodes = md.Document(
        extensionSet: md.ExtensionSet.gitHubFlavored,
        encodeHtml: false,
      ).parse(src);
      blocks.addAll(_blocks(nodes, base));
    }
    if (blocks.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) const SizedBox(height: 9),
          blocks[i],
        ],
      ],
    );
  }

  /// 先把 `$$...$$` / `\[...\]` 这种独立公式切出去：markdown 不认识它们，
  /// 混在段落里会原样吐出 `$$`。
  List<_MathSegment> _splitDisplayMath(String source) {
    final out = <_MathSegment>[];
    final pattern = RegExp(r'\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]');
    var start = 0;
    for (final match in pattern.allMatches(source)) {
      if (match.start > start) {
        out.add(_MathSegment.text(source.substring(start, match.start)));
      }
      final tex = (match.group(1) ?? match.group(2) ?? '').trim();
      if (tex.isNotEmpty) out.add(_MathSegment.math(tex));
      start = match.end;
    }
    if (start < source.length) {
      out.add(_MathSegment.text(source.substring(start)));
    }
    return out;
  }

  Widget _mathBlock(String tex, TextStyle style) {
    final fallback = style.copyWith(color: muted, fontSize: (style.fontSize ?? 15) - 1);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Math.tex(
                tex,
                mathStyle: MathStyle.display,
                textStyle: style.copyWith(fontSize: (style.fontSize ?? 15) + 1),
                onErrorFallback: (_) => Text(tex, style: fallback),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── 公式 ───────────────────────────────────────────────────────────

  static final _inlineMath = RegExp(r'\$([^\$\n]+?)\$');

  bool _hasInlineMath(md.Element node) =>
      _inlineMath.allMatches(node.textContent).any(_looksLikeMath);

  /// `$5` 这种价格不当公式：内容里至少得有一个字母、反斜杠或公式符号。
  bool _looksLikeMath(Match match) {
    final body = match.group(1) ?? '';
    return RegExp(r'[A-Za-z\\^_{}]').hasMatch(body);
  }

  /// 段里有 `$x$`：这一段改用 Text.rich（WidgetSpan 和 SelectableText 不兼容）。
  Widget _paragraphWithMath(md.Element node, TextStyle style) {
    final spans = <InlineSpan>[];
    for (final child in node.children ?? const <md.Node>[]) {
      if (child is md.Text) {
        var start = 0;
        for (final match in _inlineMath.allMatches(child.text)) {
          if (!_looksLikeMath(match)) continue;
          if (match.start > start) {
            spans.add(TextSpan(
              text: child.text.substring(start, match.start),
              style: style,
            ));
          }
          final tex = (match.group(1) ?? '').trim();
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Math.tex(
                tex,
                mathStyle: MathStyle.text,
                textStyle: style,
                onErrorFallback: (_) => Text('\$$tex\$', style: style),
              ),
            ),
          ));
          start = match.end;
        }
        if (start < child.text.length) {
          spans.add(TextSpan(text: child.text.substring(start), style: style));
        }
        continue;
      }
      if (child is md.Element) spans.addAll(_inline([child], style));
    }
    return Text.rich(TextSpan(children: spans), style: style);
  }

  // ── 块 ─────────────────────────────────────────────────────────────

  List<Widget> _blocks(List<md.Node> nodes, TextStyle style) {
    final out = <Widget>[];
    for (final node in nodes) {
      if (node is md.Text) {
        final t = node.text.trim();
        if (t.isNotEmpty) out.add(_selectable(TextSpan(text: t, style: style), style));
        continue;
      }
      if (node is! md.Element) continue;
      switch (node.tag) {
        case 'p':
          if (_hasInlineMath(node)) {
            out.add(_paragraphWithMath(node, style));
          } else {
            out.add(_selectable(TextSpan(children: _inline(node.children, style)), style));
          }
        case 'h1':
        case 'h2':
        case 'h3':
        case 'h4':
        case 'h5':
        case 'h6':
          out.add(_heading(node, style));
        case 'pre':
          out.add(_code(node));
        case 'blockquote':
          out.add(_quote(node, style));
        case 'ul':
          out.add(_list(node, style, ordered: false));
        case 'ol':
          out.add(_list(node, style, ordered: true));
        case 'hr':
          out.add(Container(height: 1, color: rule));
        case 'table':
          out.add(_table(node, style));
        default:
          final kids = node.children;
          if (kids != null && kids.isNotEmpty) {
            out.addAll(_blocks(kids, style));
          } else {
            final t = node.textContent.trim();
            if (t.isNotEmpty) out.add(_selectable(TextSpan(text: t, style: style), style));
          }
      }
    }
    return out;
  }

  Widget _selectable(TextSpan span, TextStyle style, {int? maxLines}) {
    return SelectableText.rich(
      span,
      maxLines: maxLines,
      contextMenuBuilder: menuBuilder,
      style: style,
    );
  }

  Widget _heading(md.Element el, TextStyle style) {
    final level = int.tryParse(el.tag.substring(1)) ?? 1;
    final scale = switch (level) {
      // 照 Hanako 的 .md-content h1..h6：1.2 / 1.1 / 1.05 / 1em。
      1 => 1.2,
      2 => 1.1,
      3 => 1.05,
      _ => 1.0,
    };
    final h = serif.copyWith(
      fontSize: (base.fontSize ?? 15) * scale,
      height: 1.35,
      fontWeight: level <= 2 ? FontWeight.w600 : FontWeight.w500,
    );
    return Padding(
      padding: EdgeInsets.only(top: level <= 2 ? 4 : 2),
      child: _selectable(TextSpan(children: _inline(el.children, h)), h),
    );
  }

  Widget _code(md.Element el) {
    // 语言写在里面的 <code class="language-xxx"> 上，不在 <pre> 上。
    String lang = '';
    final codeEl = (el.children ?? const <md.Node>[])
        .whereType<md.Element>()
        .where((e) => e.tag == 'code')
        .firstOrNull;
    final cls = codeEl?.attributes['class'] ?? '';
    if (cls.startsWith('language-')) {
      lang = cls.substring(9);
    } else if (cls.trim().isNotEmpty) {
      lang = cls.trim();
    }
    final code = el.textContent.replaceFirst(RegExp(r'\n+$'), '');
    final mono = base.copyWith(
      fontFamily: _monoFamily,
      fontFamilyFallback: _monoFallback,
      fontSize: 12,
      height: 1.62,
      color: muted,
    );
    final label = lang.isEmpty ? '代码' : lang;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: codeBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: rule.withValues(alpha: 0.8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Builder(
            builder: (context) => Container(
              padding: const EdgeInsets.fromLTRB(11, 6, 6, 5),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: rule.withValues(alpha: 0.55)),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: base.copyWith(
                        fontFamily: _monoFamily,
                        fontFamilyFallback: _monoFallback,
                        fontSize: 10.5,
                        height: 1.2,
                        letterSpacing: 0.2,
                        color: muted.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: code));
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(
                          content: Text('代码已复制'),
                          behavior: SnackBarBehavior.floating,
                          duration: Duration(milliseconds: 900),
                        ),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.copy_rounded,
                            size: 12,
                            color: muted.withValues(alpha: 0.85),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '复制',
                            style: mono.copyWith(fontSize: 11, height: 1.2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(11, 8, 11, 10),
              child: SelectableText(
                code,
                contextMenuBuilder: menuBuilder,
                style: mono,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _quote(md.Element el, TextStyle style) {
    final inner = base.copyWith(color: muted);
    final kids = el.children ?? const <md.Node>[];
    return Container(
      padding: const EdgeInsets.only(left: 11),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: accent.withValues(alpha: 0.38), width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: _blocks(kids, inner),
      ),
    );
  }

  Widget _list(md.Element el, TextStyle style, {required bool ordered, int depth = 0}) {
    final items = (el.children ?? const <md.Node>[]).whereType<md.Element>().toList();
    var index = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final li in items)
          Padding(
            padding: EdgeInsets.only(left: depth * 14.0, top: index == 0 ? 0 : 5),
            child: _listItem(
              li,
              style,
              ordered ? '${++index}.' : '•',
              ordered,
              depth,
            ),
          ),
      ],
    );
  }

  Widget _listItem(
    md.Element li,
    TextStyle style,
    String marker,
    bool ordered,
    int depth,
  ) {
    final kids = li.children ?? const <md.Node>[];
    final inline = <md.Node>[];
    final nested = <md.Element>[];
    for (final node in kids) {
      if (node is md.Element && (node.tag == 'ul' || node.tag == 'ol')) {
        nested.add(node);
      } else {
        inline.add(node);
      }
    }
    final markerStyle = style.copyWith(
      color: accent,
      fontSize: (style.fontSize ?? 15) * (ordered ? 0.86 : 1),
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: ordered ? 20 : 13,
          child: Text(marker, style: markerStyle),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _selectable(TextSpan(children: _inline(inline, style)), style),
              for (final n in nested)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _list(n, style, ordered: n.tag == 'ol', depth: depth + 1),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _table(md.Element el, TextStyle style) {
    // markdown 包的表格节点是 table > thead/tbody > tr > th/td，
    // 不是 table > tr：先摊平，否则每一行会被塞进第一列。
    final rows = <List<md.Element>>[];
    for (final section in (el.children ?? const <md.Node>[]).whereType<md.Element>()) {
      final trs = section.tag == 'tr'
          ? <md.Element>[section]
          : (section.children ?? const <md.Node>[])
              .whereType<md.Element>()
              .where((e) => e.tag == 'tr');
      for (final tr in trs) {
        final cells = (tr.children ?? const <md.Node>[])
            .whereType<md.Element>()
            .where((e) => e.tag == 'th' || e.tag == 'td')
            .toList();
        if (cells.isNotEmpty) rows.add(cells);
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    final colCount = rows.fold<int>(0, (n, row) => math.max(n, row.length));
    final cell = style.copyWith(fontSize: (style.fontSize ?? 15) - 1, height: 1.45);
    final head = cell.copyWith(fontWeight: FontWeight.w600);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              border: TableBorder.all(color: rule.withValues(alpha: 0.8)),
              defaultVerticalAlignment: TableCellVerticalAlignment.top,
              children: [
                for (var r = 0; r < rows.length; r++)
                  TableRow(
                    decoration: r == 0
                        ? BoxDecoration(color: codeBg)
                        : (r.isEven
                            ? BoxDecoration(color: codeBg.withValues(alpha: 0.35))
                            : null),
                    children: [
                      for (var c = 0; c < colCount; c++)
                        Padding(
                          padding: EdgeInsets.fromLTRB(9, r == 0 ? 8 : 7, 9, 7),
                          child: c < rows[r].length
                              ? Text.rich(
                                  TextSpan(
                                    children: _inline(
                                      rows[r][c].children,
                                      r == 0 ? head : cell,
                                    ),
                                  ),
                                  style: r == 0 ? head : cell,
                                )
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── 行内 ───────────────────────────────────────────────────────────

  List<InlineSpan> _inline(List<md.Node>? nodes, TextStyle style) {
    final out = <InlineSpan>[];
    for (final node in nodes ?? const <md.Node>[]) {
      if (node is md.Text) {
        out.add(TextSpan(text: node.text, style: style));
        continue;
      }
      if (node is! md.Element) continue;
      switch (node.tag) {
        case 'text':
          out.add(TextSpan(text: node.textContent, style: style));
        case 'strong':
        case 'b':
          out.addAll(_inline(node.children, style.copyWith(fontWeight: FontWeight.w600)));
        case 'em':
        case 'i':
          out.addAll(_inline(node.children, style.copyWith(fontStyle: FontStyle.italic)));
        case 'del':
        case 's':
          out.addAll(
            _inline(node.children, style.copyWith(decoration: TextDecoration.lineThrough)),
          );
        case 'code':
          out.add(
            TextSpan(
              text: node.textContent,
              style: style.copyWith(
                fontFamily: _monoFamily,
                fontFamilyFallback: _monoFallback,
                fontSize: (style.fontSize ?? 15) * 0.88,
                // 行内代码用淡淡一层强调色，别用整块深底压住正文。
                backgroundColor: accent.withValues(alpha: 0.10),
              ),
            ),
          );
        case 'a':
          out.addAll(
            _inline(
              node.children,
              style.copyWith(color: accent, decoration: TextDecoration.underline),
            ),
          );
        case 'br':
          out.add(TextSpan(text: '\n', style: style));
        case 'img':
          final alt = node.attributes['alt'] ?? '图';
          out.add(TextSpan(text: '［$alt］', style: style.copyWith(color: muted)));
        default:
          out.addAll(_inline(node.children, style));
      }
    }
    return out;
  }
}

/// 按 `$$...$$` 切出来的一段：要么是 markdown 文本，要么是一条公式。
class _MathSegment {
  const _MathSegment._({this.text, this.tex});

  factory _MathSegment.text(String value) => _MathSegment._(text: value);
  factory _MathSegment.math(String value) => _MathSegment._(tex: value);

  final String? text;
  final String? tex;
}
