import 'package:appflowy_editor/appflowy_editor.dart';

/// 便笺正文（网页里 Tiptap 序列化出来的那套 markdown）↔ appflowy 的 Document。
///
/// 为什么不用库自带的 markdownToDocument / documentToMarkdown：
/// 实测那一对会把 `2. xxx` 重排成 `1. xxx`、把图片整块吃掉、块之间也不留空行。
/// 便笺的正文是和网页端、手机端共用的同一份文件，格式一改就互相读不回来，
/// 所以这里自己写一层，规则严格照着现在网页写出来的样子：
///
/// ```
/// 一段普通的话
///
/// - 无序一
/// - 无序二
///
/// 1. 有序一
/// 2. 有序二
///
/// - [ ] 没做
/// - [x] 做完了
/// >
/// > 引用
///
/// ![图片](/api/note/image/<32位>.<ext>)
/// ```
///
/// 规则：同类块紧挨着不空行，类型一变就空一行。
class NoteMd {
  const NoteMd._();

  static const _img = r'!['; // 只是给下面正则标个锚点

  /// 图片：![alt](/api/note/image/....jpg)
  static final _reImage = RegExp(r'^!\[([^\]]*)\]\(([^)]+)\)\s*$');
  static final _reHeading = RegExp(r'^(#{1,6})\s+(.*)$');
  static final _reTodo = RegExp(r'^[-*]\s+\[([ xX])\]\s+(.*)$');
  static final _reBullet = RegExp(r'^[-*]\s+(.*)$');
  static final _reNumber = RegExp(r'^(\d+)\.\s+(.*)$');
  static final _reQuote = RegExp(r'^>\s?(.*)$');
  static final _reDivider = RegExp(r'^(-{3,}|\*{3,}|_{3,})\s*$');

  // ── 读：markdown → Document ────────────────────────────

  static Document parse(String md) {
    final nodes = <Node>[];
    final lines = md.replaceAll('\r\n', '\n').split('\n');

    // 段落里允许有换行：连续的非空行合成一段，空行才分段。
    final para = <String>[];
    void flush() {
      if (para.isEmpty) return;
      nodes.add(_node('paragraph', para.join('\n')));
      para.clear();
    }

    for (final raw in lines) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        flush();
        continue;
      }

      final t = line.trim();

      flush();
      final img = _reImage.firstMatch(t);
      if (img != null) {
        // 不给宽度的话，appflowy 会拿整屏宽度当图片宽——纸就那么宽，图会顶满。
        nodes.add(imageNode(url: img.group(2)!.trim(), align: 'center', width: 240));
        continue;
      }

      flush();
      if (_reDivider.hasMatch(t) && _reHeading.firstMatch(t) == null) {
        nodes.add(Node(type: 'divider'));
        continue;
      }

      flush();
      final h = _reHeading.firstMatch(t);
      if (h != null) {
        final level = h.group(1)!.length;
        nodes.add(_node('heading', h.group(2) ?? '', extra: {'level': level}));
        continue;
      }

      flush();
      final todo = _reTodo.firstMatch(t);
      if (todo != null) {
        final done = todo.group(1)!.toLowerCase() == 'x';
        nodes.add(_node('todo_list', todo.group(2) ?? '', extra: {'checked': done}));
        continue;
      }

      flush();
      final num = _reNumber.firstMatch(t);
      if (num != null) {
        nodes.add(_node('numbered_list', num.group(2) ?? ''));
        continue;
      }

      flush();
      final bullet = _reBullet.firstMatch(t);
      if (bullet != null) {
        nodes.add(_node('bulleted_list', bullet.group(1) ?? ''));
        continue;
      }

      flush();
      final q = _reQuote.firstMatch(t);
      if (q != null) {
        nodes.add(_node('quote', q.group(1) ?? ''));
        continue;
      }

      para.add(line);
    }
    flush();

    if (nodes.isEmpty) {
      nodes.add(_node('paragraph', ''));
    }

    return Document(root: Node(type: 'page', children: nodes));
  }

  /// 造一个自带文本的块（段落、标题）。
  static Node _node(
    String type,
    String text, {
    Map<String, Object?> extra = const {},
  }) =>
      Node(
        type: type,
        attributes: {
          'delta': (Delta()..insert(text)).toJson(),
          ...extra,
        },
      );

  // ── 写：Document → markdown ────────────────────────────

  static String write(Document doc) {
    final out = <String>[];
    String? lastType;
    var numIndex = 0;

    for (final node in doc.root.children) {
      final type = node.type;
      final text = _textOf(node);

      // 有序列表换号要从 1 重新数；其他块一变就空一行。
      if (type == 'numbered_list') {
        numIndex++;
      } else {
        numIndex = 0;
      }

      final fam = _family(type);
      final sameFamily = fam != null && fam == _family(lastType);
      if (lastType != null && !sameFamily) out.add('');

      switch (type) {
        case 'heading':
          final level = (node.attributes['level'] as num?)?.toInt() ?? 1;
          out.add('${'#' * level.clamp(1, 6)} $text');
          break;
        case 'bulleted_list':
          out.add('- $text');
          break;
        case 'numbered_list':
          out.add('$numIndex. $text');
          break;
        case 'todo_list':
          final checked = node.attributes['checked'] == true;
          out.add('- [${checked ? 'x' : ' '}] $text');
          break;
        case 'quote':
          out.add('> $text');
          break;
        case 'divider':
          out.add('---');
          break;
        case 'image':
          final url = '${node.attributes['url'] ?? ''}';
          if (url.isNotEmpty) out.add('![图片]($url)');
          break;
        case 'paragraph':
        default:
          if (text.trim().isNotEmpty) out.add(text);
          break;
      }

      lastType = type;
    }

    // 结尾统一一个换行，和网页写出来的文件一致。
    return '${out.join('\n')}\n';
  }

  /// 列表、待办、引用算"紧挨着的一族"，族内不空行。
  static String? _family(String? type) {
    if (type == 'paragraph' || type == null) return null; // 段落之间必须空行
    switch (type) {
      case 'bulleted_list':
      case 'numbered_list':
      case 'todo_list':
      case 'quote':
        return 'list';
      default:
        return type;
    }
  }

  /// 取一个块里的文字：容器（列表等）在子段落上，段落标题在自己身上。
  static String _textOf(Node node) {
    final own = _inline(node.delta);
    if (own.isNotEmpty) return own;
    for (final child in node.children) {
      final t = _inline(child.delta);
      if (t.isNotEmpty) return t;
    }
    return '';
  }

  /// 把 delta 拼回带 markdown 标记的行内文本。
  static String _inline(Delta? delta) {
    if (delta == null) return '';
    final buf = StringBuffer();
    for (final op in delta.toJson()) {
      final insert = op['insert'];
      if (insert is! String) continue; // 行内图片之类的先不管
      final attrs = op['attributes'];
      if (attrs is Map && attrs['bold'] == true) {
        buf.write('**$insert**');
      } else if (attrs is Map && attrs['italic'] == true) {
        buf.write('_${insert}_');
      } else if (attrs is Map && attrs['code'] == true) {
        buf.write('`$insert`');
      } else {
        buf.write(insert);
      }
    }
    return buf.toString();
  }
}
