import 'package:flutter/material.dart';

/// 手帐的视觉令牌，和 web/kit/tokens.css 保持同一套数字。
/// 圆角只有六档：28 / 20 / 14 / 11 / 8 / 4。
class R {
  static const double frame = 28;
  static const double xl = 20;
  static const double lg = 14;
  static const double md = 11;
  static const double sm = 8;
  static const double xs = 4;
}

class Tokens {
  final Color desk; // 页面底
  final Color win; // 大面
  final Color panel; // 卡片
  final Color white; // 更亮的一层
  final Color line; // 描边
  final Color ink; // 主文字
  final Color wob; // 次文字
  final Color rose; // 强调
  final Color roseDeep; // 强调深
  final Color dot; // 纸点

  const Tokens({
    required this.desk,
    required this.win,
    required this.panel,
    required this.white,
    required this.line,
    required this.ink,
    required this.wob,
    required this.rose,
    required this.roseDeep,
    required this.dot,
  });

  static const light = Tokens(
    desk: Color(0xFFE7E0CF),
    win: Color(0xFFFBF7EC),
    panel: Color(0xFFFDFBF3),
    white: Color(0xFFFFFDF6),
    line: Color(0xFFE7DDC9),
    ink: Color(0xFF4A4152),
    wob: Color(0xFF68616F),
    rose: Color(0xFF8D6BB8),
    roseDeep: Color(0xFF6F5394),
    dot: Color(0xFFD6C8AE),
  );

  static const dark = Tokens(
    desk: Color(0xFF1B1920),
    win: Color(0xFF26222D),
    panel: Color(0xFF2E2937),
    white: Color(0xFF332D3D),
    line: Color(0xFF3C3646),
    ink: Color(0xFFEEEAF4),
    wob: Color(0xFFB5B2BD),
    rose: Color(0xFFB9A0D9),
    roseDeep: Color(0xFFCBB6E6),
    dot: Color(0xFF3A3444),
  );

  static Tokens of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// 中文优先的字体栈：标题用衬线，正文用无衬线。
///
/// 正文**不点名族名**，跟 Conduit 一样交给系统（iOS SF / Android Roboto，
/// 中文由系统回退到 Noto/Source Han）。测试要出图时把它设成 'Roboto'，
/// 并把一份含中文的字体注册到同名族，否则无头渲染会掉进测试默认字形。
String? kSans;
const kSerif = 'Noto Serif CJK SC';
const kSerifFallback = <String>[
  'Noto Serif SC',
  'Source Han Serif SC',
  'Songti SC',
  'serif',
];
const kSansFallback = <String>[
  'Noto Sans CJK SC',
  'Noto Sans SC',
  'Source Han Sans SC',
  'sans-serif',
];

/// 手帐首页（网页版 app-palette 那套）用的纸白底与紫调强调。
/// 和 web/kit/tokens.css 里的 --h-* 是同一组数值：
/// 底 #F8F8F6 / 卡片 #FFFFFF / 墨 #29262D / 次文字 #6F6B77 / 紫 #9C85B8。
/// 原生页面用它，WebView 里那些页面自己带样式，不用管。
class HomeSkin {
  final Color desk;
  final Color card;
  final Color line;
  final Color ink;
  final Color muted;
  final Color purple;
  final Color purpleInk;
  final Color purpleSoft;

  /// 卡片上那颗按钮的紫：网页里用的是 --rose / --rose-deep 这一对。
  final Color rose;
  final Color roseDeep;

  const HomeSkin({
    required this.desk,
    required this.card,
    required this.line,
    required this.ink,
    required this.muted,
    required this.purple,
    required this.purpleInk,
    required this.purpleSoft,
    required this.rose,
    required this.roseDeep,
  });

  static const light = HomeSkin(
    desk: Color(0xFFF8F8F6),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFEDEBF0),
    ink: Color(0xFF29262D),
    muted: Color(0xFF6F6B77),
    purple: Color(0xFF9C85B8),
    purpleInk: Color(0xFF7A6496),
    purpleSoft: Color(0xFFDDD2E8),
    rose: Color(0xFF8D6BB8),
    roseDeep: Color(0xFF6F5394),
  );

  static const dark = HomeSkin(
    desk: Color(0xFF1B1920),
    card: Color(0xFF2C2A32),
    line: Color(0xFF393640),
    ink: Color(0xFFEDEAF2),
    muted: Color(0xFFABA7B3),
    purple: Color(0xFFB9A0D9),
    purpleInk: Color(0xFFBCA5DB),
    purpleSoft: Color(0xFF4A4058),
    rose: Color(0xFFB9A0D9),
    roseDeep: Color(0xFFCBB6E6),
  );

  bool get isDark => desk.computeLuminance() < 0.4;

  static HomeSkin of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// Hana Soft Bento is scoped to the panel home; other native pages keep their
/// existing palette and the app still resolves light/dark via ThemeController.
class HanaSkin {
  static const lightChrome = HomeSkin(
    desk: Color(0xFFFAF8F5),
    card: Color(0xFFFFFDF9),
    line: Color(0xFFE6DFEA),
    ink: Color(0xFF302B40),
    muted: Color(0xFF71697F),
    purple: Color(0xFF9274BA),
    purpleInk: Color(0xFF694A91),
    purpleSoft: Color(0xFFEFE8F7),
    rose: Color(0xFF9274BA),
    roseDeep: Color(0xFF694A91),
  );

  static const radius = 22.0;
  static const gutter = 16.0;
  static const gap = 12.0;

  final HomeSkin chrome;
  const HanaSkin(this.chrome);

  static HanaSkin of(BuildContext context) => HanaSkin(
    Theme.of(context).brightness == Brightness.dark
        ? HomeSkin.dark
        : lightChrome,
  );

  bool get dark => chrome.isDark;
  Color get faint => dark ? const Color(0xFF9E96A8) : const Color(0xFFA29AAF);
  Color get project => dark ? const Color(0xFF32283F) : const Color(0xFFEFE8F7);
  Color get stock => dark ? const Color(0xFF28342D) : const Color(0xFFEEF3EC);
  Color get engineer =>
      dark ? const Color(0xFF373129) : const Color(0xFFF4EEE5);
  Color get photos => chrome.card;
  Color get notes => dark ? const Color(0xFF2C3040) : const Color(0xFFEDF0F8);
  Color get positive =>
      dark ? const Color(0xFFACC9A7) : const Color(0xFF41754C);
  Color get negative =>
      dark ? const Color(0xFFDEA9A4) : const Color(0xFF9D4F4C);
}

ThemeData buildTheme(Brightness brightness) {
  final t = brightness == Brightness.dark ? Tokens.dark : Tokens.light;
  final base = ThemeData(brightness: brightness, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: t.desk,
    colorScheme: base.colorScheme.copyWith(
      primary: t.roseDeep,
      surface: t.panel,
      onSurface: t.ink,
    ),
    splashFactory: InkSparkle.splashFactory,
    textTheme: base.textTheme.apply(
      bodyColor: t.ink,
      displayColor: t.ink,
      fontFamilyFallback: kSansFallback,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.roseDeep,
      selectionColor: t.rose.withValues(alpha: 0.22),
      selectionHandleColor: t.roseDeep,
    ),
  );
}

/// 标题样式：衬线，字距略松，贴近手帐里那份纸面感。
TextStyle serifStyle(
  Tokens t, {
  double size = 26,
  FontWeight weight = FontWeight.w600,
  Color? color,
  double height = 1.25,
}) => TextStyle(
  fontFamily: kSerif,
  fontFamilyFallback: kSerifFallback,
  fontSize: size,
  fontWeight: weight,
  color: color ?? t.ink,
  height: height,
  letterSpacing: 0.2,
);

TextStyle sansStyle(
  Tokens t, {
  double size = 15,
  FontWeight weight = FontWeight.w400,
  Color? color,
  double height = 1.4,
  double letterSpacing = 0,
}) => TextStyle(
  fontFamily: kSans,
  fontSize: size,
  fontWeight: weight,
  color: color ?? t.ink,
  height: height,
  letterSpacing: letterSpacing,
  fontFamilyFallback: kSansFallback,
);
