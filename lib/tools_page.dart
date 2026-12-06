import 'package:flutter/material.dart';

import 'api.dart';
import 'hand_config.dart';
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
                        const SizedBox(height: 12),
                        _pairEntry(context, n, t),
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

  /// 换一台电脑：卡上是入口，点开才展开四步（2026-12-06）。
  Widget _pairEntry(BuildContext context, NoteInk n, Tokens t) {
    return _card(
      n,
      onTap: () => _openPairSheet(context, n, t),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        child: Row(
          children: [
            Icon(Icons.devices_other_outlined, size: 18, color: n.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '换一台电脑',
                    style: sansStyle(
                      t,
                      size: 13,
                      weight: FontWeight.w600,
                      color: n.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '换手机 / 换电脑时照这个走',
                    style: sansStyle(t, size: 11.5, color: n.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: n.muted.withValues(alpha: 0.8),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openPairSheet(BuildContext context, NoteInk n, Tokens t) async {
    const steps = <(String, String)>[
      ('1', '电脑浏览器开 http://<电脑名>:8765/pair'),
      ('2', '点「生成配对码」，十分钟内有效，一码用一次'),
      ('3', '把地址和 6 位码填在下面，点「连上它」'),
      ('4', '连上后这台手机一直用它，旧手机不用动'),
    ];
    final baseCtrl = TextEditingController(
      text: HandConfig.base.isNotEmpty ? HandConfig.base : kBaseUrl,
    );
    final codeCtrl = TextEditingController();
    var busy = false;
    String? error;
    String? okText;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final inset = MediaQuery.of(ctx).padding.bottom;
          Future<void> submit() async {
            if (busy) return;
            setSheet(() {
              busy = true;
              error = null;
              okText = null;
            });
            try {
              final res = await claimPair(
                base: baseCtrl.text,
                code: codeCtrl.text,
                name: '小花的手机',
              );
              final token = '${res['token'] ?? ''}';
              if ((res['ok'] ?? false) != true || token.isEmpty) {
                setSheet(() {
                  busy = false;
                  error = '${res['detail'] ?? '配对没成，再要一个码试试'}';
                });
                return;
              }
              final device = res['device'];
              await HandConfig.save(
                baseIn: baseCtrl.text,
                tokenIn: token,
                nameIn: device is Map ? '${device['name'] ?? ''}' : '',
              );
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop(true);
            } catch (e) {
              setSheet(() {
                busy = false;
                error = '$e';
              });
            }
          }

          return Container(
            margin: EdgeInsets.only(top: MediaQuery.of(ctx).size.height * 0.10),
            decoration: BoxDecoration(
              color: n.paper,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(22),
              ),
            ),
            padding: EdgeInsets.fromLTRB(20, 10, 20, 18 + inset),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: n.rule,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Icon(
                        Icons.devices_other_outlined,
                        size: 20,
                        color: n.accent,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '换一台电脑',
                        style: sansStyle(
                          t,
                          size: 17,
                          weight: FontWeight.w700,
                          color: n.ink,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '地址和口令不是写死的；换电脑、换网段都走这条。',
                    style: sansStyle(
                      t,
                      size: 12.5,
                      color: n.muted,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final (num, text) in steps)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 19,
                            height: 19,
                            alignment: Alignment.center,
                            margin: const EdgeInsets.only(top: 1),
                            decoration: BoxDecoration(
                              color: n.accent.withValues(alpha: 0.10),
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              num,
                              style: sansStyle(
                                t,
                                size: 11,
                                weight: FontWeight.w600,
                                color: n.accent,
                                height: 1,
                              ),
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              text,
                              style: sansStyle(
                                t,
                                size: 13.5,
                                color: n.ink,
                                height: 1.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: baseCtrl,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    style: sansStyle(t, size: 13),
                    decoration: InputDecoration(
                      labelText: '电脑地址',
                      hintText: 'http://192.168.1.10:8765/',
                      isDense: true,
                      border: const OutlineInputBorder(),
                      labelStyle: sansStyle(t, size: 12.5, color: n.muted),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: codeCtrl,
                    autocorrect: false,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 6,
                    style: sansStyle(t, size: 16, letterSpacing: 4),
                    decoration: InputDecoration(
                      labelText: '6 位配对码',
                      hintText: 'ABC123',
                      isDense: true,
                      counterText: '',
                      border: const OutlineInputBorder(),
                      labelStyle: sansStyle(t, size: 12.5, color: n.muted),
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: sansStyle(t, size: 12, color: const Color(0xFFB45A5A)),
                    ),
                  ],
                  if (okText != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      okText!,
                      style: sansStyle(t, size: 12, color: n.accent),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: busy ? null : submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: n.accent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        minimumSize: const Size(0, 46),
                      ),
                      child: busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text('连上它', style: sansStyle(t, size: 14)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '旧手机不用动；不想要了回 /pair 页撤销。收藏夹归档、审美库收图、下小说这些写动作，会先弹确认条。',
                    style: sansStyle(t, size: 11.5, color: n.muted, height: 1.6),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    baseCtrl.dispose();
    codeCtrl.dispose();
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('连上了，接下来用它'), duration: Duration(seconds: 2)),
      );
    }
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
