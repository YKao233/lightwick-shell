import 'package:flutter/material.dart';

import 'api.dart';
import 'note_ink.dart';
import 'theme.dart';
import 'web_kit.dart';

/// 工具页：底栏「工具」那一格。
///
/// 报告、体检、Token 面板、小说下载原来散在底栏和卡片墙上，
/// 2026-11-28 收进这一页。2026-12-01 换成 Hana Soft Bento：
/// 上面一张报告库索引（真实分组数、份数、最近改动四条），
/// 下面三件工具按内容轻重排成两小一大，最后一行同步时间。
class ToolsPage extends StatelessWidget {
  final HomeSkin skin;
  final HandData? data;
  final ToolStats? stats;
  final double dockClearance;
  final void Function(String title, String url) onOpen;

  const ToolsPage({
    super.key,
    required this.skin,
    required this.data,
    required this.stats,
    required this.onOpen,
    this.dockClearance = 0,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final n = NoteInk.of(dark);
    final t = Tokens.of(context);
    final reports = _reportItems(data);
    final groups = _reportGroups(data);

    return ColoredBox(
      color: n.bg,
      child: LayoutBuilder(
        builder: (context, box) {
          // 卡片不多，下面常剩一片空纸。页面够高才把小狗伏案放进那片空白，
          // 它只是背景装饰（不吃高度），矮屏宁可不放，也不去压卡片和同步行。
          // 阈值按「卡片+同步行大约占 470px、小狗 126px、底栏留白 90px」算的：
          // 不到 700 的 body（600 高的测试面、横屏）就不放，避免压住同步行。
          final roomy = box.maxHeight >= 700;
          return SizedBox.expand(
            child: Stack(
              children: [
                if (roomy)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: dockClearance + 6,
                    child: IgnorePointer(
                      child: Opacity(
                        // 深色下把线稿压淡，免得米色桌面在暗底上糊成一块亮斑。
                        opacity: dark ? 0.42 : 1,
                        child: Image.asset(
                          'assets/art/hana-welcome.webp',
                          height: 126,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                SafeArea(
                  bottom: false,
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      16,
                      10,
                      16,
                      12 + dockClearance,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _pageHead(n, t, reports.length, groups),
                        const SizedBox(height: 12),
                        _libraryCard(n, t, reports, groups),
                        const SizedBox(height: 12),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _miniCard(
                                  n,
                                  t,
                                  icon: Icons.fact_check_outlined,
                                  title: '体检',
                                  value: _checkupCount(data)?.toString() ?? '—',
                                  unit: '项检查',
                                  onTap: () =>
                                      onOpen('体检', appViewUrl('checkup')),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _miniCard(
                                  n,
                                  t,
                                  icon: Icons.edit_outlined,
                                  title: 'Token 面板',
                                  value: _tokenValue(stats?.todayTokens),
                                  unit: _tokenUnit(stats?.todayTokens),
                                  onTap: () => onOpen(
                                    'Token 面板',
                                    HandApi.urlFor(
                                      'reports/Token面板/Token用量面板.html',
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        _novelCard(n, t),
                        const SizedBox(height: 6),
                        _syncLine(n, t, stats),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _pageHead(NoteInk n, Tokens t, int reports, int groups) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 2, 0, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'TOOLS',
                style: sansStyle(
                  t,
                  size: 10.5,
                  weight: FontWeight.w600,
                  color: n.muted,
                  letterSpacing: 1.7,
                  height: 1,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                '工具',
                style: sansStyle(
                  t,
                  size: 26,
                  weight: FontWeight.w700,
                  color: n.ink,
                  letterSpacing: -0.4,
                  height: 1.1,
                ),
              ),
            ],
          ),
          const Spacer(),
          if (reports > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '$groups 个分组 · $reports 份',
                style: sansStyle(t, size: 11.5, color: n.muted),
              ),
            ),
        ],
      ),
    );
  }

  Widget _libraryCard(NoteInk n, Tokens t, List<HandItem> reports, int groups) {
    final recent = [...reports]..sort((a, b) => b.mtime.compareTo(a.mtime));
    final shown = recent.take(4).toList(growable: false);

    return _card(
      n,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(
              children: [
                Text(
                  '报告库',
                  style: sansStyle(
                    t,
                    size: 15,
                    weight: FontWeight.w600,
                    color: n.ink,
                  ),
                ),
                const Spacer(),
                Text(
                  reports.isEmpty ? '还没读到' : '$groups 个分组',
                  style: sansStyle(t, size: 11.5, color: n.muted),
                ),
              ],
            ),
          ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Text(
                '报告库还没同步过来，下拉面板刷新一次。',
                style: sansStyle(t, size: 12.5, color: n.muted, height: 1.5),
              ),
            )
          else ...[
            const SizedBox(height: 6),
            for (var i = 0; i < shown.length; i++)
              _reportRow(n, t, shown[i], i),
          ],
          InkWell(
            onTap: () => onOpen('报告', appViewUrl('library')),
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 14, 9),
              child: Row(
                children: [
                  Text(
                    reports.isEmpty ? '打开报告库' : '全部 ${reports.length} 份',
                    style: sansStyle(
                      t,
                      size: 11.5,
                      weight: FontWeight.w600,
                      color: n.accent,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded, size: 16, color: n.accent),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reportRow(NoteInk n, Tokens t, HandItem it, int i) {
    final d = it.updated.toLocal();
    final when =
        '${d.month}/${d.day} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onOpen(it.title, HandApi.urlFor(it.path)),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
        decoration: BoxDecoration(
          border: i == 0
              ? null
              : Border(top: BorderSide(color: n.rule.withValues(alpha: 0.7))),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 76,
              child: Text(
                when,
                style: sansStyle(t, size: 11, color: n.muted, height: 1.2),
              ),
            ),
            Expanded(
              child: Text(
                it.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: sansStyle(
                  t,
                  size: 13.5,
                  weight: FontWeight.w500,
                  color: n.ink,
                  height: 1.25,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 15,
              color: n.muted.withValues(alpha: 0.55),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniCard(
    NoteInk n,
    Tokens t, {
    required IconData icon,
    required String title,
    required String value,
    required String unit,
    required VoidCallback onTap,
  }) {
    return _card(
      n,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: n.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sansStyle(
                      t,
                      size: 13,
                      weight: FontWeight.w600,
                      color: n.ink,
                    ),
                  ),
                ),
                Icon(
                  Icons.north_east_rounded,
                  size: 13,
                  color: n.muted.withValues(alpha: 0.7),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    value,
                    style: serifStyle(t, size: 27, color: n.ink, height: 1.1),
                  ),
                  const SizedBox(width: 4),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      unit,
                      style: sansStyle(t, size: 10.5, color: n.muted),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _novelCard(NoteInk n, Tokens t) {
    final novels = stats?.novelCount;
    return _card(
      n,
      onTap: () => onOpen('小说下载', HandApi.urlFor('reports/小说/小说下载.html')),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.menu_book_outlined, size: 18, color: n.accent),
                const SizedBox(width: 6),
                Text(
                  '小说下载',
                  style: sansStyle(
                    t,
                    size: 13,
                    weight: FontWeight.w600,
                    color: n.ink,
                  ),
                ),
                const Spacer(),
                Text(
                  novels == null ? '—' : '$novels 本在架',
                  style: sansStyle(t, size: 11.5, color: n.muted),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.north_east_rounded,
                  size: 13,
                  color: n.muted.withValues(alpha: 0.7),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              '想读的，慢慢存起来。',
              style: sansStyle(t, size: 12.5, color: n.muted, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _syncLine(NoteInk n, Tokens t, ToolStats? stats) {
    final at = stats?.generatedAt;
    final text = at != null
        ? '已同步 · ${at.month} 月 ${at.day} 日 ${_two(at.hour)}:${_two(at.minute)}'
        : (stats == null ? '正在同步…' : (stats.hasAny ? '已同步' : '稍后刷新'));
    return Row(
      children: [
        Container(
          width: 4,
          height: 4,
          decoration: BoxDecoration(
            color: n.accent.withValues(alpha: 0.5),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Text(text, style: sansStyle(t, size: 11, color: n.muted)),
      ],
    );
  }

  Widget _card(NoteInk n, {required Widget child, VoidCallback? onTap}) {
    final shaped = DecoratedBox(
      decoration: BoxDecoration(
        color: n.paper,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: n.rule),
        boxShadow: [
          BoxShadow(
            color: n.ink.withValues(alpha: 0.045),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: n.ink.withValues(alpha: 0.02),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(20), child: child),
    );
    if (onTap == null) return shaped;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        splashColor: n.accent.withValues(alpha: 0.08),
        highlightColor: n.accent.withValues(alpha: 0.04),
        child: shaped,
      ),
    );
  }

  static List<HandItem> _reportItems(HandData? data) {
    if (data == null) return const [];
    final out = <HandItem>[];
    for (final g in data.groups) {
      final name = g.name;
      if (name == '收藏夹' || name == '小说' || name == '摄影笔记') continue;
      out.addAll(g.items);
    }
    return out;
  }

  static int _reportGroups(HandData? data) {
    if (data == null) return 0;
    var n = 0;
    for (final g in data.groups) {
      final name = g.name;
      if (name == '收藏夹' || name == '小说' || name == '摄影笔记') continue;
      if (g.items.isEmpty) continue;
      n++;
    }
    return n;
  }

  static int? _checkupCount(HandData? data) {
    if (data == null) return null;
    var n = 0;
    for (final g in data.groups) {
      if (g.name.contains('体检')) n++;
    }
    return n;
  }

  static String _tokenValue(int? n) {
    if (n == null) return '—';
    if (n >= 100000000) return (n / 100000000).toStringAsFixed(2);
    if (n >= 10000) return (n / 10000).toStringAsFixed(1);
    return '$n';
  }

  static String _tokenUnit(int? n) {
    if (n == null) return 'tokens';
    if (n >= 100000000) return '亿 tokens';
    if (n >= 10000) return '万 tokens';
    return 'tokens';
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
}
