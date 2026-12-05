import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme.dart';

/// 「心声岛」只用于小助手，不影响其他页面的手帐主题。
class SottoSkin {
  const SottoSkin({
    required this.canvas,
    required this.ink,
    required this.muted,
    required this.line,
    required this.chrome,
    required this.incoming,
    required this.outgoing,
    required this.quote,
    required this.shadow,
    required this.pink,
    required this.heart,
    required this.wallpaper,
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
      pink,
      heart;
  final String wallpaper;

  static SottoSkin of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  Color get scrim =>
      this == dark ? const Color(0x66050913) : const Color(0x4D241D2D);
  Color get selected => pink.withValues(alpha: 0.10);
  Color get handle => muted.withValues(alpha: 0.35);

  TextStyle heading(BuildContext context) =>
      serifStyle(Tokens.of(context), size: titleSize, color: ink);
  TextStyle detail(BuildContext context) =>
      sansStyle(Tokens.of(context), size: smallSize, color: muted, height: 1.5);

  static const glassBlur = 8.0;
  static const bodySize = 14.0;
  static const smallSize = 12.0;
  static const titleSize = 17.0;
  static const target = 44.0;
  static const panel = 22.0;
  static const bubble = 20.0;
  static const pill = 999.0;
  static const followSlop = 8.0;
  static const pageGutter = 12.0;
  static const composerPad = R.xs;
  static const flower = 'assets/art/agent-sotto-flower.png';

  /// 小花的头像：垂耳小狗 + 耳后一朵花，2026-12-02 重画。
  static const avatar = 'assets/art/agent-sotto-avatar.png';
  static const user = 'assets/art/agent-sotto-user.png';

  static const light = SottoSkin(
    canvas: Color(0xFFE8E6E8),
    ink: Color(0xFF292735),
    muted: Color(0xFF534B5D),
    line: Color(0xD9FFFFFF),
    chrome: Color(0xE8F7F5F7),
    incoming: Color(0xE0FAF9FA),
    outgoing: Color(0xE6EEEBF0),
    quote: Color(0xF2F9F7F9),
    shadow: Color(0x122B2235),
    pink: Color(0xFF8C3D62),
    heart: Color(0xFFA54E76),
    wallpaper: 'assets/art/agent-sotto-light.webp',
  );
  static const dark = SottoSkin(
    canvas: Color(0xFF0A1525),
    ink: Color(0xFFF4F0F5),
    muted: Color(0xFFDAD2E1),
    line: Color(0x31D9DFEC),
    chrome: Color(0xEA263247),
    incoming: Color(0xE02C394D),
    outgoing: Color(0xE6344660),
    quote: Color(0xEB27374E),
    shadow: Color(0x29000000),
    pink: Color(0xFFF5B2CE),
    heart: Color(0xFFF1A7CB),
    wallpaper: 'assets/art/agent-sotto-dark.webp',
  );

  BoxDecoration surface(Color color, double radius, {double blur = 8}) =>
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

/// 所有助手磨砂控件共用这一层；调用端只选形状，不另配背景材质。
class SottoGlass extends StatelessWidget {
  const SottoGlass({super.key, required this.radius, required this.child});

  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = SottoSkin.of(context);
    final corners = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: [
          BoxShadow(
            color: s.shadow,
            blurRadius: 14,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: corners,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: SottoSkin.glassBlur,
            sigmaY: SottoSkin.glassBlur,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Ink(
              decoration: BoxDecoration(
                color: s.chrome,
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

Future<T?> showSottoSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: false,
  backgroundColor: Colors.transparent,
  elevation: 0,
  barrierColor: SottoSkin.of(context).scrim,
  builder: (context) => SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        SottoSkin.pageGutter,
        8,
        SottoSkin.pageGutter,
        8 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: LayoutBuilder(
        builder: (_, constraints) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: constraints.maxHeight * .86),
          child: SizedBox(
            width: double.infinity,
            child: SottoGlass(
              radius: SottoSkin.panel,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 4),
                    width: 32,
                    height: 4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(SottoSkin.pill),
                      color: SottoSkin.of(context).handle,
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
  ),
);

Future<T?> showSottoDialog<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder content,
  required List<Widget> Function(BuildContext) actions,
}) => showDialog<T>(
  context: context,
  barrierColor: SottoSkin.of(context).scrim,
  builder: (ctx) {
    final s = SottoSkin.of(ctx);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      constraints: const BoxConstraints(maxWidth: 360),
      child: SottoGlass(
        radius: SottoSkin.panel,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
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
                style: s.detail(ctx),
                child: Builder(builder: content),
              ),
              const SizedBox(height: 12),
              TextButtonTheme(
                data: TextButtonThemeData(
                  style: TextButton.styleFrom(foregroundColor: s.pink),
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
class SottoOption extends StatelessWidget {
  const SottoOption({
    super.key,
    required this.label,
    required this.onTap,
    this.detail = '',
    this.selected = false,
    this.unavailableLabel,
    this.onLongPress,
  });

  final String label, detail;
  final bool selected;
  final String? unavailableLabel;
  final VoidCallback? onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final s = SottoSkin.of(context);
    final radius = BorderRadius.circular(R.md);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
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
              constraints: const BoxConstraints(minHeight: SottoSkin.target),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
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
                              Tokens.of(context),
                              size: SottoSkin.bodySize,
                              color: onTap == null ? s.muted : s.ink,
                            ),
                          ),
                          if (detail.isNotEmpty)
                            Text(detail, style: s.detail(context)),
                        ],
                      ),
                    ),
                    if (selected || unavailableLabel != null)
                      const SizedBox(width: 8),
                    if (selected)
                      Icon(Icons.check_rounded, size: 18, color: s.pink)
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

Widget sottoTextToolbar(
  BuildContext context, {
  required TextSelectionToolbarAnchors anchors,
  required List<ContextMenuButtonItem> buttonItems,
}) {
  if (buttonItems.isEmpty) return const SizedBox.shrink();
  final s = SottoSkin.of(context);
  return TextSelectionToolbar(
    anchorAbove: anchors.primaryAnchor,
    anchorBelow: anchors.secondaryAnchor ?? anchors.primaryAnchor,
    toolbarBuilder: (_, child) => SottoGlass(radius: R.lg, child: child),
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
