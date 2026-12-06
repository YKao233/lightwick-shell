import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'hand_config.dart';
import 'theme.dart';
import 'note_ink.dart';
import 'theme_controller.dart';

/// 设置页（底栏第五格）。
///
/// 照网页版 2026-11-28 定稿的那一版复刻：大标题 + 一行副标题，
/// 四组内容（外观 / 配色 / 设备 / 数据），分组标题是小字加一条横向细线，
/// 组与组之间 30、行内 16，外面**不套**卡片边框——网页里那层 `.settings` 白卡
/// 在壳里已经由页面底色承担了，再套一层就多一道框。
///
/// 和网页版唯一的差别是它不再靠 `localStorage` 单打独斗：外观与配色走
/// [ThemeController]，改一下，App 自己和 WebView 里的手帐一起变色。
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.skin,
    this.dockClearance = 0,
    this.loadData,
    this.readOnline,
  });

  final HomeSkin skin;
  final double dockClearance;

  /// 只给离屏渲染用：本机没有设备也没有服务端时可以喂一份真实数据，
  /// 不传就走 [HandApi]。生产路径不受影响。
  final Future<HandData> Function()? loadData;
  final Future<bool?> Function()? readOnline;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _api = HandApi();

  HandData? _data;
  String? _dataError;

  /// 台式机三态：true 在线 / false 离线 / null 查不到。和网页版一致，
  /// 查不到时不禁用「开机」按钮。
  bool? _online;
  bool _readingDevices = true;
  String _deviceNote = '正在查询…';
  bool _waking = false;

  @override
  void initState() {
    super.initState();
    _loadHidden();
    _readDevices();
    // 网页里也可能改过（她直接在网页设置页点过）。第一次进来先对一次，
    // 以后就以这里为准——这就是题目要的「网页侧改动 → 原生下次打开读到最新」。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = ThemeScope.maybeOf(context);
      if (c != null) c.pullFromWeb();
    });
  }

  Future<void> _loadHidden() async {
    try {
      final loadData = widget.loadData;
      final d = loadData == null ? await _api.fetch() : await loadData();
      if (!mounted) return;
      setState(() {
        _data = d;
        _dataError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _dataError = '$e');
    }
  }

  Future<void> _readDevices() async {
    if (mounted) setState(() => _readingDevices = true);
    try {
      final readOnline = widget.readOnline;
      final online = readOnline == null
          ? await _api.wakeDeviceOnline('desktop')
          : await readOnline();
      if (!mounted) return;
      setState(() {
        _online = online;
        _readingDevices = false;
        _deviceNote = online == true
            ? '已开机 · 不用叫'
            : online == false
            ? '已关机 · 可以叫醒'
            : '查不到状态';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _online = null;
        _readingDevices = false;
        _deviceNote = '查不到状态';
      });
    }
  }

  /// 发开机信号，然后每 3 秒问一次醒没醒，最多 40 次（两分钟）。
  /// 这一段就是网页版 `doWake()` 的移植：文案「正在唤醒 · N 秒」也照抄。
  Future<void> _wake() async {
    if (_waking) return;
    HapticFeedback.selectionClick();
    setState(() {
      _waking = true;
      _deviceNote = '正在发开机信号…';
    });
    try {
      await _api.wake('desktop');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _waking = false;
        _deviceNote = '发送失败：${_short(e)}';
      });
      return;
    }
    if (!mounted) return;
    setState(() => _deviceNote = '已发出，等它醒…');

    for (var n = 1; n <= 40; n++) {
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!mounted) return;
      bool? online;
      try {
        online = await _api.wakeDeviceOnline('desktop');
      } catch (_) {
        online = null;
      }
      if (!mounted) return;
      if (online == true) {
        setState(() {
          _waking = false;
          _online = true;
          _deviceNote = '已开机';
        });
        return;
      }
      setState(() {
        _online = online;
        _deviceNote = '正在唤醒 · ${n * 3} 秒';
      });
    }
    if (!mounted) return;
    setState(() {
      _waking = false;
      _deviceNote = '还没醒 · 可以再试一次';
    });
  }

  String _short(Object e) {
    final s = e.toString();
    if (s.contains('SocketException') || s.contains('Handshake')) {
      return '手机没连上家里的网络';
    }
    return s;
  }

  /// 「已隐藏的手帐」→ 一个底部弹层，能一件件放回去。
  Future<void> _openHidden() async {
    final d = _data;
    if (d == null) {
      await _loadHidden();
      final again = _data;
      if (again == null) return;
      if (!mounted) return;
      return _showHiddenSheet(again.hidden);
    }
    return _showHiddenSheet(d.hidden);
  }

  Future<void> _showHiddenSheet(List<HiddenItem> items) async {
    if (items.isEmpty) {
      _toast('还没有隐藏的手帐。');
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final skin = HomeSkin.of(ctx);
        final t = Tokens.of(ctx);
        return _HiddenSheet(
          skin: skin,
          tokens: t,
          items: items,
          onRestore: (it) async {
            try {
              await _api.unhide(it.path);
              if (ctx.mounted) Navigator.of(ctx).pop();
              await _loadHidden();
              _toast('已放回手帐');
            } catch (e) {
              _toast('操作未确认：${_short(e)}');
            }
          },
        );
      },
    );
  }

  /// 换机：输电脑地址 + 电脑面板生成的 6 位配对码 → 换设备 token 存本地。
  /// 口令是后端发的，服务端只存 sha256；丢了在面板设置里撤销重配就行。
  Future<void> _openPairSheet() async {
    final baseCtrl = TextEditingController(
      text: HandConfig.base.isNotEmpty ? HandConfig.base : kBaseUrl,
    );
    final codeCtrl = TextEditingController();
    final n = NoteInk.of(Theme.of(context).brightness == Brightness.dark);
    var busy = false;
    String? error;

    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: n.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          Future<void> submit() async {
            if (busy) return;
            setSheet(() {
              busy = true;
              error = null;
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
                error = _short(e);
              });
            }
          }

          return Padding(
            padding: EdgeInsets.only(
              left: 18,
              right: 18,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('连一台电脑',
                    style: _sans(n, size: 15, weight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text('电脑面板里打开「设置 → 连接 → 配对」，拿到 6 位码；十分钟内有效，用一次就作废。',
                    style: _sans(n, size: 11.5, color: n.muted, height: 1.5)),
                const SizedBox(height: 14),
                TextField(
                  controller: baseCtrl,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  style: _sans(n, size: 13),
                  decoration: InputDecoration(
                    labelText: '电脑地址',
                    hintText: 'http://192.168.1.10:8765/',
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: codeCtrl,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                  style: _sans(n, size: 15, letterSpacing: 3),
                  onSubmitted: (_) => submit(),
                  decoration: InputDecoration(
                    labelText: '配对码',
                    hintText: '6 位，如 K7M2QX',
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(error!,
                      style: _sans(n, size: 11.5, color: n.accent, height: 1.4)),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: busy ? null : submit,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(busy ? '正在连…' : '连上这台电脑',
                          style: _sans(n, size: 13.5, weight: FontWeight.w600)),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    if (!mounted) return;
    if (done == true) {
      setState(() {});
      _toast('连上了，接下来用它');
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    final m = ScaffoldMessenger.maybeOf(context);
    m?.showSnackBar(
      SnackBar(
        content: Text(text, style: const TextStyle(fontSize: 12.5)),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final n = NoteInk.of(dark);
    final c = ThemeScope.of(context);
    final hiddenCount = _data?.hiddenCount;

    return ColoredBox(
      color: n.bg,
      child: SafeArea(
        bottom: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + widget.dockClearance),
          children: [
            _pageHead(n),
            const SizedBox(height: 12),
            _card(
              n,
              children: [
                _cardHead(n, '外观', hint: '跟随系统时自动换深色'),
                const SizedBox(height: 10),
                _ThemeSeg(
                  n: n,
                  value: c.theme,
                  onPick: (v) {
                    HapticFeedback.selectionClick();
                    c.setTheme(v);
                  },
                ),
                const SizedBox(height: 16),
                _miniLabel(n, '配色'),
                const SizedBox(height: 10),
                _Swatches(
                  n: n,
                  value: c.skin,
                  onPick: (v) {
                    HapticFeedback.selectionClick();
                    c.setSkin(v);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            _card(
              n,
              children: [
                _cardHead(n, '设备'),
                const SizedBox(height: 4),
                _SettingRow(
                  n: n,
                  icon: Icons.desktop_windows_outlined,
                  title: '台式机',
                  subtitle: _deviceNote,
                  action: _online == true
                      ? '已开机'
                      : (_readingDevices && !_waking ? '查询中' : '开机'),
                  busy: _waking,
                  enabled: !_waking && _online != true,
                  onTap: _wake,
                ),
              ],
            ),
            const SizedBox(height: 12),
            _card(
              n,
              children: [
                _cardHead(n, '数据'),
                const SizedBox(height: 4),
                _SettingRow(
                  n: n,
                  icon: Icons.visibility_off_outlined,
                  title: '已隐藏的手帐',
                  subtitle: hiddenCount == null
                      ? (_dataError != null ? '读不到数量' : '正在查…')
                      : '$hiddenCount 项，可随时放回',
                  action: '查看',
                  enabled: hiddenCount != null && hiddenCount > 0,
                  onTap: _openHidden,
                ),
                _rowDivider(n),
                _SettingRow(
                  n: n,
                  icon: Icons.sync_rounded,
                  title: '同步列表',
                  subtitle: '重新获取电脑上的真实资料',
                  action: '刷新',
                  onTap: () async {
                    HapticFeedback.selectionClick();
                    await _loadHidden();
                    await _readDevices();
                    if (!mounted) return;
                    _toast(_dataError == null ? '已同步' : '同步失败：$_dataError');
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            _card(
              n,
              children: [
                _cardHead(n, '连接', hint: '手帐服务'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _serverLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _sans(n, size: 12.5, color: n.ink, height: 1.4),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _PillButton(
                      n: n,
                      label: '复制',
                      onTap: () async {
                        HapticFeedback.selectionClick();
                        await Clipboard.setData(ClipboardData(text: kBaseUrl));
                        _toast('已复制服务地址');
                      },
                    ),
                  ],
                ),
                _rowDivider(n),
                _SettingRow(
                  n: n,
                  icon: Icons.swap_horiz_rounded,
                  title: '换一台电脑',
                  subtitle: HandConfig.paired
                      ? '已配对${HandConfig.name.isEmpty ? '' : '：${HandConfig.name}'}'
                      : '用电脑上的配对码把手机连过去',
                  action: '配对',
                  onTap: _openPairSheet,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String get _serverLabel {
    final u = Uri.tryParse(kBaseUrl);
    if (u == null || u.host.isEmpty) return kBaseUrl;
    return u.hasPort ? '${u.host}:${u.port}' : u.host;
  }

  /// 页头：SETTINGS 小标 + 「设置」，右边一句「只影响这台手机」。
  Widget _pageHead(NoteInk n) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'SETTINGS',
                style: _sans(
                  n,
                  size: 10.5,
                  weight: FontWeight.w600,
                  color: n.muted,
                  letterSpacing: 1.7,
                  height: 1,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '设置',
                style: _sans(
                  n,
                  size: 26,
                  weight: FontWeight.w700,
                  color: n.ink,
                  letterSpacing: -0.4,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Text('只影响这台手机', style: _sans(n, size: 11.5, color: n.muted)),
        ),
      ],
    );
  }

  /// 一张纸卡片：圆角 20、1px 同色系描边、两层极浅阴影（和便签/收藏同一套）。
  Widget _card(NoteInk n, {required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  Widget _cardHead(NoteInk n, String text, {String? hint}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          text,
          style: _sans(
            n,
            size: 13.5,
            weight: FontWeight.w600,
            color: n.ink,
            height: 1.2,
          ),
        ),
        if (hint != null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: _sans(n, size: 11, color: n.muted, height: 1.2),
            ),
          ),
        ],
      ],
    );
  }

  Widget _miniLabel(NoteInk n, String text) {
    return Text(text, style: _sans(n, size: 11.5, color: n.muted, height: 1.2));
  }

  Widget _rowDivider(NoteInk n) {
    return Padding(
      padding: const EdgeInsets.only(left: 42),
      child: Container(height: 1, color: n.rule.withValues(alpha: 0.85)),
    );
  }
}

/// 页内统一的正文样式：和主题里的 sansStyle 同一套（只差一个 Tokens 参数，
/// 这几页的颜色都走 NoteInk，不需要主题色兜底）。
TextStyle _sans(
  NoteInk n, {
  double size = 15,
  FontWeight weight = FontWeight.w400,
  Color? color,
  double height = 1.4,
  double letterSpacing = 0,
}) => TextStyle(
  fontSize: size,
  fontWeight: weight,
  color: color ?? n.ink,
  height: height,
  letterSpacing: letterSpacing,
  fontFamilyFallback: kSansFallback,
);

/// 外观分段：底槽比纸面低一档，选中那颗是纸色小胶囊。
class _ThemeSeg extends StatelessWidget {
  final NoteInk n;
  final ThemeChoice value;
  final ValueChanged<ThemeChoice> onPick;

  const _ThemeSeg({required this.n, required this.value, required this.onPick});

  static const _items = <(ThemeChoice, String)>[
    (ThemeChoice.light, '浅色'),
    (ThemeChoice.dark, '暗色'),
    (ThemeChoice.system, '跟随系统'),
  ];

  @override
  Widget build(BuildContext context) {
    final trough = Color.alphaBlend(
      n.accent.withValues(alpha: n.isDark ? 0.12 : 0.07),
      n.paper,
    );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trough,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: n.rule),
      ),
      child: Row(
        children: [
          for (final (id, label) in _items)
            Expanded(
              child: _SegButton(
                n: n,
                label: label,
                active: id == value,
                onTap: () => onPick(id),
              ),
            ),
        ],
      ),
    );
  }
}

class _SegButton extends StatelessWidget {
  final NoteInk n;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _SegButton({
    required this.n,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? n.paper : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: active ? n.rule : Colors.transparent),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: n.ink.withValues(alpha: n.isDark ? 0.22 : 0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _sans(
            n,
            size: 12.5,
            weight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? n.ink : n.muted,
          ),
        ),
      ),
    );
  }
}

/// 配色：五格圆点色卡，选中的那格外面套一圈同色细环，名字在下面。
class _Swatches extends StatelessWidget {
  final NoteInk n;
  final SkinChoice value;
  final ValueChanged<SkinChoice> onPick;

  const _Swatches({required this.n, required this.value, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final perRow = box.maxWidth < 300 ? 3 : 5;
        const gap = 6.0;
        final width = (box.maxWidth - gap * (perRow - 1)) / perRow;
        return Wrap(
          spacing: gap,
          runSpacing: 10,
          children: [
            for (final spec in SkinSpec.all)
              SizedBox(
                width: width,
                child: _Swatch(
                  n: n,
                  spec: spec,
                  active: spec.id == value,
                  onTap: () => onPick(spec.id),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Swatch extends StatelessWidget {
  final NoteInk n;
  final SkinSpec spec;
  final bool active;
  final VoidCallback onTap;

  const _Swatch({
    required this.n,
    required this.spec,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 30,
              height: 30,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: active ? n.accent : Colors.transparent,
                  width: 1.5,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: n.ink.withValues(alpha: 0.08)),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [spec.desk, spec.win],
                  ),
                ),
                child: Center(
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: spec.accent,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              spec.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _sans(
                n,
                size: 11,
                weight: active ? FontWeight.w600 : FontWeight.w400,
                color: active ? n.ink : n.muted,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一行设置：左边图标 + 标题与一行小字，右边一颗描边小按钮。
class _SettingRow extends StatelessWidget {
  final NoteInk n;
  final IconData icon;
  final String title;
  final String subtitle;
  final String action;
  final bool enabled;
  final bool busy;
  final VoidCallback onTap;

  const _SettingRow({
    required this.n,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onTap,
    this.enabled = true,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final canTap = enabled && !busy;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Color.alphaBlend(
                n.accent.withValues(alpha: n.isDark ? 0.16 : 0.10),
                n.paper,
              ),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 16, color: n.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: _sans(
                    n,
                    size: 13.5,
                    weight: FontWeight.w500,
                    color: n.ink,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: _sans(n, size: 11.5, color: n.muted, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _PillButton(
            n: n,
            label: action,
            enabled: canTap,
            busy: busy,
            onTap: onTap,
          ),
        ],
      ),
    );
  }
}

/// 行尾那颗小按钮：44 高、10 圆角、1px 描边，按下变淡紫底。
class _PillButton extends StatelessWidget {
  final NoteInk n;
  final String label;
  final bool enabled;
  final bool busy;
  final VoidCallback onTap;

  const _PillButton({
    required this.n,
    required this.label,
    required this.onTap,
    this.enabled = true,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = enabled ? n.accent : n.muted;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minWidth: 64),
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              n.accent.withValues(alpha: enabled ? 0.10 : 0.04),
              n.paper,
            ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: n.rule),
          ),
          child: busy
              ? SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: n.accent,
                  ),
                )
              : Text(
                  label,
                  style: _sans(
                    n,
                    size: 12.5,
                    weight: FontWeight.w500,
                    color: fg,
                  ),
                ),
        ),
      ),
    );
  }
}

/// 已隐藏列表：底部弹层，一行一件，右边「放回」。
class _HiddenSheet extends StatelessWidget {
  final HomeSkin skin;
  final Tokens tokens;
  final List<HiddenItem> items;
  final Future<void> Function(HiddenItem) onRestore;

  const _HiddenSheet({
    required this.skin,
    required this.tokens,
    required this.items,
    required this.onRestore,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.78,
      ),
      decoration: BoxDecoration(
        color: skin.desk,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(R.xl)),
        border: Border.all(color: skin.line),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '已隐藏的手帐',
                      style: sansStyle(
                        tokens,
                        size: 15,
                        weight: FontWeight.w600,
                        color: skin.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, size: 18),
                    color: skin.muted,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Container(height: 1, color: skin.line),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                itemCount: items.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, thickness: 1, color: skin.line),
                itemBuilder: (context, i) {
                  final it = items[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                it.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: sansStyle(
                                  tokens,
                                  size: 13.5,
                                  color: skin.ink,
                                ),
                              ),
                              if (!it.exists) ...[
                                const SizedBox(height: 3),
                                Text(
                                  '文件已不在原处',
                                  style: sansStyle(
                                    tokens,
                                    size: 11,
                                    color: skin.muted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        _PillButton(
                          n: NoteInk.of(skin.isDark),
                          label: '放回',
                          onTap: () => onRestore(it),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
