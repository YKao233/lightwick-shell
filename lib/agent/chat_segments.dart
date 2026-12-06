/// 把一条回复切成几段，让手机上看起来是一条一条说的话，
/// 而不是一整段砸过来（2026-12-06）。
///
/// 规则很简单：
/// - 空行分段（`\n` 前后多一个空行都算），这是模型被要求用的分隔；
/// - 代码块（``` 围起来的）不切，里面本来就有空行；
/// - 太短的段（一个标点、一个字）并回上一段，免得抖出一颗孤零零的气泡；
/// - 什么都没切出来时，原样返回一段。
List<String> chatSegments(String text) {
  final raw = text.replaceAll('\r\n', '\n').trim();
  if (raw.isEmpty) return const [];

  final out = <String>[];
  final buffer = StringBuffer();
  var fenced = false;

  void flush() {
    final piece = buffer.toString().trim();
    buffer.clear();
    if (piece.isEmpty) return;
    if (out.isNotEmpty && _floatOnly(piece)) {
      out[out.length - 1] = '${out.last}\n$piece';
      return;
    }
    out.add(piece);
  }

  for (final line in raw.split('\n')) {
    final isFence = line.trimLeft().startsWith('```');
    if (isFence) {
      fenced = !fenced;
      buffer.writeln(line);
      continue;
    }
    if (!fenced && line.trim().isEmpty) {
      flush();
      continue;
    }
    buffer.writeln(line);
  }
  flush();

  if (out.isEmpty) return [raw];
  return out;
}

/// 只有一个字或一个标点的段，贴回上一段。
bool _floatOnly(String piece) {
  final compact = piece.replaceAll(RegExp(r'\s'), '');
  if (compact.length > 2) return false;
  return RegExp(r'^[\s\W_]+$', unicode: true).hasMatch(compact) || compact.length <= 2;
}
