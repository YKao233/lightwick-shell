import 'package:flutter/material.dart';

/// 便笺自己的配色，跟主 App 那套保持一致：Hana Soft Bento 的米白纸面 + 雾紫强调。
/// 便笺不再单独走米黄/墨绿，深色时是一层暗紫灰。
class NoteInk {
  final Color bg;
  final Color paper;
  final Color ink;
  final Color muted;
  final Color rule;
  final Color accent;

  /// 便笺页顶部那张卡片用的纸面（深色时是深一号的紫灰）。
  final Color headCard;

  /// 这套色是不是深色模式的那一套。
  final bool isDark;

  const NoteInk({
    required this.bg,
    required this.paper,
    required this.ink,
    required this.muted,
    required this.rule,
    required this.accent,
    required this.headCard,
    required this.isDark,
  });

  static const light = NoteInk(
    bg: Color(0xFFFAF8F5),
    paper: Color(0xFFFFFDF9),
    ink: Color(0xFF302B40),
    muted: Color(0xFF635C71),
    rule: Color(0xFFE9E3DA),
    accent: Color(0xFF6C548E),
    headCard: Color(0xFFFFFDF9),
    isDark: false,
  );

  static const dark = NoteInk(
    bg: Color(0xFF1B1921),
    paper: Color(0xFF242129),
    ink: Color(0xFFEDEAF2),
    muted: Color(0xFFA9A3B6),
    rule: Color(0xFF3A3543),
    accent: Color(0xFFC3B2DE),
    headCard: Color(0xFF242129),
    isDark: true,
  );

  static NoteInk of(bool darkMode) => darkMode ? dark : light;
}
