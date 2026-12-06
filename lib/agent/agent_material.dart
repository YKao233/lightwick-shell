import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme.dart';

/// 「Conduit」是小助手专用的材质：白纸、黑字、一层薄雾，不跟着整机
/// 手帐主题走。换肤、换壁纸都不该把这块的安静弄丢。
class ConduitSkin {
  const ConduitSkin({
    required this.canvas,
    required this.ink,
    required this.muted,
    required this.line,
    required this.chrome,
    required this.incoming,
    required this.outgoing,
    required this.quote,
    required this.shadow,
    required this.accent,
    required this.heart,
  });

  final Color canvas,
      ink,
      muted,
      line,
      chrome,
      incoming,
      outgoing,
      quote,
      shadow,
      accent,
      heart;

  static ConduitSkin of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// 弹层后面那层暗幕。Conduit 用纯黑半透明，不用带色的。
  Color get scrim =>
      this == dark ? const Color(0x99000000) : const Color(0x52000000);
  Color get selected =>
      this == dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F5);
  Color get handle => muted.withValues(alpha: 0.32);
  /// 旧调用点沿用的名字：卡片、记忆条上的品牌色。
  Color get pink => heart;

  TextStyle heading(BuildContext context) => sansStyle(
    Tokens.of(context),
    size: 27,
    weight: FontWeight.w700,
    color: ink,
    height: 1.24,
    letterSpacing: -0.3,
  );
  TextStyle body(BuildContext context) => sansStyle(
    Tokens.of(context),
    size: bodySize,
    color: ink,
    height: 1.65,
  );
  TextStyle detail(BuildContext context) => sansStyle(
    Tokens.of(context),
    size: smallSize,
    color: muted,
    height: 1.5,
  );

  static const glassBlur = 22.0;
  static const bodySize = 16.5;
  static const smallSize = 12.5;
  static const titleSize = 15.5;
  static const target = 44.0;
  static const panel = 28.0;
  static const bubble = 22.0;
  static const capsule = 28.0;
  static const pill = 999.0;
  static const followSlop = 8.0;
  static const pageGutter = 16.0;

  static const flower = 'assets/art/agent-sotto-flower.png';
  static const avatar = 'assets/art/agent-sotto-avatar.png';
  static const mark = 'assets/art/agent-sotto-mark.png';
  static const user = 'assets/art/agent-sotto-user.png';

  static const light = ConduitSkin(
    canvas: Color(0xFFFFFFFF),
    ink: Color(0xFF0B0B0C),
    muted: Color(0xFF6E6E73),
    line: Color(0xFFE9E9EC),
    chrome: Color(0xF2FFFFFF),
    incoming: Color(0xFFF4F4F6),
    outgoing: Color(0xFFF4F4F6),
    quote: Color(0xFFF7F7F9),
    shadow: Color(0x14000000),
    accent: Color(0xFF0B0B0C),
    heart: Color(0xFFB56684),
  );
  static const dark = ConduitSkin(
    canvas: Color(0xFF000000),
    ink: Color(0xFFF5F5F7),
    muted: Color(0xFF9A9AA0),
    line: Color(0xFF26262A),
    chrome: Color(0xE61C1C1E),
    incoming: Color(0xFF1C1C1E),
    outgoing: Color(0xFF1C1C1E),
    quote: Color(0xFF141416),
    shadow: Color(0x40000000),
    accent: Color(0xFFF5F5F7),
    heart: Color(0xFFE2A5B8),
  );

  BoxDecoration surface(Color color, double radius, {double blur = 16}) =>
      BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: line),
        boxShadow: [
          BoxShadow(
            color: shadow,
            blurRadius: blur,
            offset: const Offset(0, 2),
          ),
        ],
      );
}

/// 页头胶囊和输入坞共用的一层薄雾。只给「浮在内容上」的控件用；
/// 弹层、卡片用实心的 [ConduitPanel]。
class ConduitGlass extends StatelessWidget {
  const ConduitGlass({
    super.key,
    required this.radius,
    required this.child,
    this.color,
  });

  final double radius;
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final s = ConduitSkin.of(context);
    final corners = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: [
          BoxShadow(
            color: s.shadow,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: corners,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: ConduitSkin.glassBlur,
            sigmaY: ConduitSkin.glassBlur,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Ink(
              decoration: BoxDecoration(
                color: color ?? s.chrome,
                borderRadius: corners,
                border: Border.all(color: s.line),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 实心面板：弹层、对话框、卡片的底。和玻璃分开，是为了不让一整张
/// 列表都糊在后面的正文上。
class ConduitPanel extends StatelessWidget {
  const ConduitPanel({
    super.key,
    required this.radius,
    required this.child,
    this.sideBorder = true,
  });

  final BorderRadius radius;
  final Widget child;
  final bool sideBorder;

  @override
  Widget build(BuildContext context) {
    final s = ConduitSkin.of(context);
    return Container(
      decoration: BoxDecoration(
        color: s.canvas,
        borderRadius: radius,
        border: sideBorder ? Border.all(color: s.line) : null,
        boxShadow: [
          BoxShadow(
            color: s.shadow,
            blurRadius: 36,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(borderRadius: radius, child: child),
    );
  }
}

Future<T?> showConduitSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: false,
  backgroundColor: Colors.transparent,
  elevation: 0,
  barrierColor: ConduitSkin.of(context).scrim,
  builder: (context) {
    final s = ConduitSkin.of(context);
    final screen = MediaQuery.sizeOf(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: screen.height * .88,
          ),
          child: SizedBox(
            width: double.infinity,
            child: ConduitPanel(
              key: const ValueKey('conduit-sheet'),
              radius: const BorderRadius.vertical(top: Radius.circular(28)),
              sideBorder: false,
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 6),
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(ConduitSkin.pill),
                          color: s.handle,
                        ),
                      ),
                    ),
                    Flexible(child: Builder(builder: builder)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  },
);

Future<T?> showConduitDialog<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder content,
  required List<Widget> Function(BuildContext) actions,
}) => showDialog<T>(
  context: context,
  barrierColor: ConduitSkin.of(context).scrim,
  builder: (ctx) {
    final s = ConduitSkin.of(ctx);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
      constraints: const BoxConstraints(maxWidth: 360),
      child: ConduitPanel(
        radius: BorderRadius.circular(26),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: s.heading(ctx)),
              ),
              const SizedBox(height: 8),
              DefaultTextStyle(
                style: s.detail(ctx).copyWith(height: 1.6),
                child: Builder(builder: content),
              ),
              const SizedBox(height: 14),
              TextButtonTheme(
                data: TextButtonThemeData(
                  style: TextButton.styleFrom(
                    foregroundColor: s.accent,
                    textStyle: sansStyle(
                      Tokens.of(ctx),
                      size: 14.5,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
                child: OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: 8,
                  children: actions(ctx),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  },
);

/// 模型和对话共用选项样式与选中反馈。
class ConduitOption extends StatelessWidget {
  const ConduitOption({
    super.key,
    required this.label,
    required this.onTap,
    this.detail = '',
    this.selected = false,
    this.unavailableLabel,
    this.onLongPress,
    this.trailing,
  });

  final String label, detail;
  final bool selected;
  /// 右侧那行小字（会话列表用来放最近一次改动的时间）。
  final String? trailing;
  final String? unavailableLabel;
  final VoidCallback? onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final s = ConduitSkin.of(context);
    final t = Tokens.of(context);
    final radius = BorderRadius.circular(14);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Semantics(
        selected: selected,
        enabled: onTap != null,
        button: true,
        child: Ink(
          decoration: BoxDecoration(
            color: selected ? s.selected : null,
            borderRadius: radius,
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            onLongPress: onLongPress,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: sansStyle(
                              t,
                              size: 15,
                              weight: FontWeight.w500,
                              color: onTap == null ? s.muted : s.ink,
                              height: 1.35,
                            ),
                          ),
                          if (detail.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(detail, style: s.detail(context)),
                            ),
                        ],
                      ),
                    ),
                    if (trailing != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Text(trailing!, style: s.detail(context)),
                      ),
                    if (selected)
                      Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Icon(
                          Icons.check_rounded,
                          size: 19,
                          color: s.accent,
                        ),
                      )
                    else if (unavailableLabel != null)
                      Text(unavailableLabel!, style: s.detail(context)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget conduitTextToolbar(
  BuildContext context, {
  required TextSelectionToolbarAnchors anchors,
  required List<ContextMenuButtonItem> buttonItems,
}) {
  if (buttonItems.isEmpty) return const SizedBox.shrink();
  final s = ConduitSkin.of(context);
  return TextSelectionToolbar(
    anchorAbove: anchors.primaryAnchor,
    anchorBelow: anchors.secondaryAnchor ?? anchors.primaryAnchor,
    toolbarBuilder: (_, child) => ConduitGlass(radius: 14, child: child),
    children: [
      for (final item in buttonItems)
        TextButton(
          onPressed: item.onPressed,
          style: TextButton.styleFrom(foregroundColor: s.ink),
          child: Text(
            AdaptiveTextSelectionToolbar.getButtonLabel(context, item),
          ),
        ),
    ],
  );
}
