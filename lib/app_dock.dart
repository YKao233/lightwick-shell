import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'theme.dart';

/// 底栏上的一个入口：图标 + 文字。
///
/// 前五格是壳的页签（面板 / 便笺 / 收藏 / 工具 / 设置）；最后那格是动作，
/// 点一下直接打开小助手，不换页签，所以永远不亮胶囊。
/// 首页和全屏页（从卡片墙点开的那种）共用这一份，两处画出来一定一样。
class DockEntry {
  final String label;
  final IconData icon;

  /// 动作格：点它是马上做一件事，不是切页签。
  final bool action;

  const DockEntry(this.label, this.icon, {this.action = false});
}

const List<DockEntry> kDockEntries = <DockEntry>[
  DockEntry('面板', Icons.grid_view_rounded),
  DockEntry('便笺', Icons.sticky_note_2_outlined),
  DockEntry('收藏', Icons.bookmark_border_rounded),
  DockEntry('工具', Icons.handyman_outlined),
  DockEntry('设置', Icons.tune_rounded),
  DockEntry('小助手', Icons.auto_awesome_outlined, action: true),
];

/// 底栏：浮在纸上的一颗玻璃药丸。
///
/// 规矩只有三条：
///   一、它是浮着的——左右各留 16，底下留 8，不贴边，像一颗搁在纸上的东西；
///   二、选中的那格是一颗淡紫胶囊，横向撑到这一格，图标和字还是竖排居中；
///   三、字和图标都很小（16 / 10.5），底栏是配角，别抢页面的戏。
///
/// 网页版自己那份底栏在壳里是藏起来的（app_dock 的存在就是为了只留这一套），
/// 所以这里画的是全 App 唯一的那一条。
class AppDock extends StatelessWidget {
  final HomeSkin skin;

  /// 当前选中第几格；null 表示这一屏不属于任何一个页签（没有胶囊）。
  final int? current;

  final ValueChanged<int> onPick;

  /// 点底栏最后一格（小助手）。null 时那一格只是一块不响应的摆设。
  final VoidCallback? onAssistant;

  final bool hana;
  final bool liquidGlass;
  final bool glassReady;

  const AppDock({
    super.key,
    required this.skin,
    required this.current,
    required this.onPick,
    this.onAssistant,
    this.hana = false,
    this.liquidGlass = false,
    this.glassReady = true,
  });

  static const _hanaIcons = [
    Icons.grid_view_rounded,
    Icons.edit_note_rounded,
    Icons.favorite_border_rounded,
    Icons.handyman_outlined,
    Icons.settings_outlined,
    Icons.auto_awesome_rounded,
  ];

  static const _panelBottomGap = 8.0;
  static const _standardPanelHeight = 54.0;
  static const standardHeight = _standardPanelHeight + _panelBottomGap;
  static const _hanaVerticalPadding = EdgeInsets.fromLTRB(12, 5, 12, 6);

  static double _hanaTileHeight(BuildContext context) =>
      35 + MediaQuery.textScalerOf(context).scale(11) * 1.2;

  /// 底栏只有一处决定「点下去干什么」：页签交给 onPick，动作格直接触发。
  void _tap(int i) {
    if (kDockEntries[i].action) {
      onAssistant?.call();
      return;
    }
    onPick(i);
  }

  /// Space added after the last card; the viewport itself still draws behind us.
  static double floatingClearance(BuildContext context) =>
      _hanaTileHeight(context) +
      _hanaVerticalPadding.vertical +
      _panelBottomGap +
      MediaQuery.paddingOf(context).bottom;

  Widget _hanaRow(BuildContext context, {Color? idleInk}) {
    final t = Tokens.of(context);
    final inactive = idleInk ?? skin.muted;
    final tileRadius = BorderRadius.circular(16);
    return Row(
      children: [
        for (var i = 0; i < kDockEntries.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Semantics(
                selected: current == i,
                button: true,
                child: Ink(
                  height: _hanaTileHeight(context),
                  decoration: BoxDecoration(
                    color: i == current ? skin.purpleSoft : null,
                    borderRadius: tileRadius,
                  ),
                  child: InkWell(
                    borderRadius: tileRadius,
                    onTap: () => _tap(i),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _hanaIcons[i],
                          size: 22,
                          color: i == current ? skin.purpleInk : inactive,
                        ),
                        const SizedBox(height: 3),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              kDockEntries[i].label,
                              style: sansStyle(
                                t,
                                size: 11,
                                color: i == current ? skin.purpleInk : inactive,
                                weight: i == current
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _hanaGlass(BuildContext context) {
    const shape = LiquidRoundedSuperellipse(borderRadius: 28);
    final padding = Padding(
      padding: _hanaVerticalPadding,
      // The theme's main ink holds up better over moving card colors.
      child: _hanaRow(context, idleInk: skin.ink),
    );
    Widget surface;
    final highContrast = MediaQuery.highContrastOf(context);
    if (!glassReady || highContrast) {
      surface = Material(
        color: skin.card,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: padding,
      );
    } else {
      final premium = ui.ImageFilter.isShaderFilterSupported;
      surface = GlassContainer(
        shape: shape,
        useOwnLayer: true,
        quality: premium ? GlassQuality.premium : GlassQuality.minimal,
        settings: LiquidGlassSettings(
          // Let the card supply more of the color. Retain a darker scrim in
          // dark mode so bright artwork doesn't wash out the light labels.
          glassColor: skin.card.withValues(alpha: skin.isDark ? 0.70 : 0.46),
          thickness: 18,
          blur: 5,
          chromaticAberration: 0.012,
          refractiveIndex: 1.20,
          saturation: 1.05,
          lightIntensity: 0.60,
          rimLight: 0.40,
        ),
        child: Material(
          type: MaterialType.transparency,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: padding,
        ),
      );
    }
    // On flat pages refraction alone is invisible. Paint a narrow rim in the
    // foreground, not into the backdrop sampled by the glass shader.
    final rim = CustomPaint(
      key: const ValueKey('hana-dock-rim'),
      foregroundPainter: _HanaDockRim(
        shape: shape,
        skin: skin,
        highContrast: highContrast,
      ),
      child: surface,
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          HanaSkin.gutter,
          0,
          HanaSkin.gutter,
          _panelBottomGap,
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: 680 - HanaSkin.gutter * 2,
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                rim,
                PositionedDirectional(
                  end: -HanaSkin.gap,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Image.asset(
                      'assets/art/hana-dock-puppy.png',
                      key: const ValueKey('hana-dock-puppy'),
                      width: 30,
                      height: 24,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (hana) {
      if (liquidGlass) return _hanaGlass(context);
      return Material(
        color: skin.card,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          side: BorderSide(color: skin.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: _hanaVerticalPadding,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: _hanaRow(context),
            ),
          ),
        ),
      );
    }
    final t = Tokens.of(context);
    final activeInk = skin.isDark
        ? const Color(0xFFD8C7F0)
        : const Color(0xFF6F5394);
    final idle = skin.isDark
        ? const Color(0xFF9A96A4)
        : const Color(0xFF6F6B77);
    // 药丸本身不是一块死白：拿卡片色兑一点桌面色，再压一层透明，
    // 底下的东西能隐约透出来，像一块磨砂的糖。
    final glass = skin.isDark
        ? skin.card.withValues(alpha: 0.88)
        : Color.alphaBlend(
            skin.card.withValues(alpha: 0.30),
            skin.desk,
          ).withValues(alpha: 0.86);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, _panelBottomGap),
        child: Container(
          height: _standardPanelHeight,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: glass,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: skin.line.withValues(alpha: 0.9)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: skin.isDark ? 0.38 : 0.10,
                ),
                blurRadius: 24,
                spreadRadius: -16,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            children: [
              for (var i = 0; i < kDockEntries.length; i++)
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final active = i == current;
                      // 胶囊横向撑到这一格；字和图标不动，只把底板拉开。
                      final width = active
                          ? (box.maxWidth - 6).clamp(40.0, 64.0).toDouble()
                          : 40.0;
                      return InkWell(
                        onTap: () => _tap(i),
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: 44,
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              width: width,
                              height: 44,
                              // 非选中态只留 4 的边：六格时一格只有 40 宽，
                              // 「小助手」三个字要放得下。
                              padding: active
                                  ? EdgeInsets.zero
                                  : const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                color: active
                                    ? skin.purpleSoft.withValues(
                                        alpha: skin.isDark ? 0.72 : 0.55,
                                      )
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    kDockEntries[i].icon,
                                    size: 16,
                                    color: active ? activeInk : idle,
                                  ),
                                  const SizedBox(height: 2),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      kDockEntries[i].label,
                                      maxLines: 1,
                                      style: sansStyle(
                                        t,
                                        size: 10.5,
                                        weight: active
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: active ? activeInk : idle,
                                        height: 1.15,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HanaDockRim extends CustomPainter {
  const _HanaDockRim({
    required this.shape,
    required this.skin,
    required this.highContrast,
  });

  final LiquidRoundedSuperellipse shape;
  final HomeSkin skin;
  final bool highContrast;

  static const _rimWidth = 1.25;
  static const _highlightWidth = 0.75;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    if (bounds.isEmpty) return;
    final dark = skin.isDark;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _rimWidth;
    if (highContrast) {
      edge.color = skin.ink;
    } else {
      edge.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          skin.ink.withValues(alpha: dark ? 0.46 : 0.20),
          skin.ink.withValues(alpha: dark ? 0.20 : 0.29),
        ],
      ).createShader(bounds);
    }
    canvas.drawPath(shape.getOuterPath(bounds.deflate(_rimWidth / 2)), edge);
    if (highContrast) return;

    final shine = dark
        ? skin.ink.withValues(alpha: 0.20)
        : skin.card.withValues(alpha: 0.90);
    final highlight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _highlightWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [shine, shine.withValues(alpha: 0.05)],
      ).createShader(bounds);
    canvas.drawPath(
      shape.getOuterPath(bounds.deflate(_rimWidth + _highlightWidth / 2)),
      highlight,
    );
  }

  @override
  bool shouldRepaint(_HanaDockRim oldDelegate) =>
      shape != oldDelegate.shape ||
      skin != oldDelegate.skin ||
      highContrast != oldDelegate.highContrast;
}
