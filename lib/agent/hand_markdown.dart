import 'dart:io';

import 'package:flutter/material.dart';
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
    final nodes = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    ).parse(text);
    final blocks = _blocks(nodes, base);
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
          out.add(_selectable(TextSpan(children: _inline(node.children, style)), style));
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
      1 => 1.34,
      2 => 1.22,
      3 => 1.12,
      _ => 1.04,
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
    final code = el.textContent.replaceFirst(RegExp(r'\n+$'), '');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
      decoration: BoxDecoration(
        color: codeBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: SelectableText(
        code,
        contextMenuBuilder: menuBuilder,
        style: base.copyWith(
          fontFamily: _monoFamily,
          fontFamilyFallback: _monoFallback,
          fontSize: 12,
          height: 1.62,
          color: muted,
        ),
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
    final rows = (el.children ?? const <md.Node>[]).whereType<md.Element>().toList();
    final cell = style.copyWith(fontSize: (style.fontSize ?? 15) - 1, height: 1.5);
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: rule),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < rows.length; r++)
            Container(
              decoration: BoxDecoration(
                border: r == rows.length - 1
                    ? null
                    : Border(bottom: BorderSide(color: rule.withValues(alpha: 0.6))),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final td in (rows[r].children ?? const <md.Node>[]).whereType<md.Element>())
                    Expanded(
                      child: _selectable(
                        TextSpan(
                          children: _inline(
                            td.children,
                            r == 0 ? cell.copyWith(fontWeight: FontWeight.w600) : cell,
                          ),
                        ),
                        cell,
                      ),
                    ),
                ],
              ),
            ),
        ],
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
