import 'package:dart_agent_core/dart_agent_core.dart';

/// 服务端的聊天接口最多收 80 条消息（chat_server.py 里那句 TOO_LONG）。
/// 一条带工具的往返就能占十几条，聊上二三十轮必定撞线——这是以前真正卡人的地方。
///
/// 所以每次发话前把它压到 [maxMessages] 以内：留下最近几轮原文，更早的折成
/// 几行要点放进系统提示。屏幕上的聊天记录一条不删（那是 [_AgentPageState._bubbles] 的事），
/// 折掉的只是「这次要发给模型的东西」。
///
/// 返回折出来的要点，调用方拿去拼进系统提示。
String fitHistory(
  AgentState state, {
  int maxMessages = 46,
  int keepMessages = 16,
}) {
  final msgs = state.history.messages;
  final earlier = ((state.metadata['digest'] as String?) ?? '').trim();
  if (msgs.length <= maxMessages) return earlier;

  // 切点必须落在 UserMessage 上：从中间切会把「工具调用 + 结果」拆成两半，
  // 上游会直接 400。
  var start = -1;
  for (var i = msgs.length - 1; i >= 0; i--) {
    if (msgs[i] is UserMessage && msgs.length - i >= keepMessages) {
      start = i;
      break;
    }
  }
  if (start <= 0) {
    // 找不到合适的切点（比如不到两轮），就只留尾巴，别硬切。
    start = msgs.length - keepMessages;
    if (start < 0) start = 0;
  }

  final folded = msgs.sublist(0, start);
  final lines = <String>[];
  for (final m in folded) {
    if (m is UserMessage) {
      final text = m.contents.whereType<TextPart>().map((p) => p.text).join(' ').trim();
      if (text.isNotEmpty) lines.add('她说过：${_clip(text, 90)}');
    } else if (m is ModelMessage) {
      final text = (m.textOutput ?? '').trim();
      if (text.isNotEmpty) lines.add('你说过：${_clip(text, 70)}');
    }
  }

  var combined = [if (earlier.isNotEmpty) earlier, ...lines].join('\n');
  combined = _keepTail(combined, 1600);

  msgs.removeRange(0, start);
  state.metadata['digest'] = combined;
  return combined;
}

String _clip(String text, int max) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ');
  return flat.length <= max ? flat : '${flat.substring(0, max)}…';
}

/// 留最后一段，但别从半行开始。
String _keepTail(String text, int max) {
  if (text.length <= max) return text;
  var tail = text.substring(text.length - max);
  final cut = tail.indexOf('\n');
  if (cut >= 0 && cut < tail.length - 1) tail = tail.substring(cut + 1);
  return '……${tail.trim()}';
}
