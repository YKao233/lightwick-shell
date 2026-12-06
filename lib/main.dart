import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'api.dart';
import 'hand_config.dart';
import 'home_page.dart';
import 'note_local.dart';
import 'share_bridge.dart';
import 'theme.dart';
import 'theme_controller.dart';

/// 把面板口令写进 WebView 的 Cookie。
/// 服务器要「项目面板 / 工程师档案」这类接口时认的就是这个 cookie；
/// 不写的话，页面会拿到 401 登录页，工程师面板就会显示「部分档案读取失败」。
///
/// 注意这次不是唯一保险：真正让 cookie 一定在的是 api.dart 里的 panelLoginUrl()
/// （服务器 Set-Cookie + 302）。这里传的 domain 带 scheme，是因为 Android 的
/// CookieManager 要一个能解析的 URL，裸域名它经常会默默吞掉。
Future<void> seedPanelCookie() async {
  if (kPanelKey.isEmpty) return;
  final base = Uri.parse(kBaseUrl);
  final domain = '${base.scheme}://${base.host}';
  final path = base.path.isEmpty ? '/' : base.path;
  try {
    await WebViewCookieManager().setCookie(
      WebViewCookie(
        name: 'harness_panel',
        value: kPanelKey,
        domain: domain,
        path: path,
      ),
    );
  } catch (_) {
    // 写不进去不算致命：普通页面照样能开，只有要口令的接口会 401，
    // 那些页面走 panelLoginUrl 那道握手。
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 连哪台电脑：配对过的手机用自己存的地址和 token，没配过的退回编译期那份。
  // 放在最前面——后面 seedPanelCookie 和所有请求都读 kBaseUrl / kPanelKey。
  try {
    await HandConfig.load();
  } catch (_) {}
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent),
  );
  // 先等 cookie 落盘：页签第一次加载紧跟在 runApp 后面，不留竞争窗口。
  // 写不进去也不挡开机（panelLoginUrl 那道握手也会补上）。
  try {
    await seedPanelCookie();
  } catch (_) {}
  // 手机分享进来的内容先接住，冷启动那份等首页建好再弹。
  ShareInbox.init();

  // 便笺里那几张图的高宽比：有了它，图片块在读便笺时就能先占住位置。
  try {
    await NoteLocal.loadRatios();
  } catch (_) {}

  // 外观 / 配色的唯一真相。先把它从磁盘读出来再开画：
  // 读盘是几毫秒的事，但晚一步就会先闪一帧浅色再跳深色。
  // 目录问原生那侧的 `filesDir` 通道（agent 也是这么拿的）；
  // 问不到就退回内存版，这次先用着，下次冷启动回默认——不值得为它挡住开机。
  SettingsStore store;
  try {
    store = FileSettingsStore(await mobileSettingsPath());
  } catch (_) {
    store = MemorySettingsStore();
  }
  final controller = ThemeController(store: store);
  await controller.load();

  var glassReady = true;
  try {
    await LiquidGlassWidgets.initialize();
  } catch (error) {
    glassReady = false;
    debugPrint('Hana glass preload failed: $error');
  }
  runApp(HandShellApp(theme: controller, glassReady: glassReady));
}

class HandShellApp extends StatelessWidget {
  const HandShellApp({super.key, required this.theme, this.glassReady = true});

  final ThemeController theme;
  final bool glassReady;

  @override
  Widget build(BuildContext context) {
    return ThemeScope(
      controller: theme,
      child: AnimatedBuilder(
        animation: theme,
        builder: (context, _) => MaterialApp(
          title: '小花手帐',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          // 三档跟着设置走：浅色 / 暗色 / 跟随系统。
          themeMode: theme.mode,
          home: HomePage(glassReady: glassReady),
        ),
      ),
    );
  }
}
