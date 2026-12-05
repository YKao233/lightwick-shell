import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'api.dart';
import 'edge_back.dart';
import 'share_bridge.dart';
import 'theme.dart';
import 'theme_controller.dart';
import 'web_kit.dart';

/// 壳里的一个「网页页签」：项目 / 收藏 / 体检 / 设置这四个，
/// 内容仍然是原来那份 index.html，只是由壳的底栏带着走。
///
/// 不带自己的标题栏——标题和导航都交给外面的壳。
class WebTab extends StatefulWidget {
  const WebTab({
    super.key,
    required this.title,
    required this.url,
    required this.onLeave,
    this.onState,
  });

  final String title;
  final String url;

  /// 网页要跳回手帐首页时叫一声，壳切回「面板」。
  final VoidCallback onLeave;

  /// 把这张网页的状态交出去，外层拿它处理返回键。
  final void Function(WebTabState?)? onState;

  @override
  State<WebTab> createState() => WebTabState();
}

class WebTabState extends State<WebTab> {
  late final WebViewController _web;

  /// 交给 ThemeController 的那张「门把手」：设置页一改外观，
  /// controller 就顺着它往这张网页里灌一段 JS，页面当场变色。
  WebLink? _link;

  double _progress = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (req) {
            if (!isAppRootUrl(req.url)) return NavigationDecision.navigate;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) widget.onLeave();
            });
            return NavigationDecision.prevent;
          },
          onProgress: (p) {
            if (!mounted) return;
            setState(() => _progress = (p / 100).clamp(0.0, 1.0));
          },
          onPageStarted: (_) {
            if (!mounted) return;
            setState(() {
              _loading = true;
              _error = null;
            });
          },
          onPageFinished: (_) {
            if (!mounted) return;
            setState(() => _loading = false);
            // 每页都补一次 DeskPage.share / DeskPage.save，换页不丢。
            injectDeskShim(_web);
            // 页面一开就把外观推下去，进来第一眼就是对的颜色，不用等她自己点。
            final c = ThemeScope.maybeOf(context);
            if (c != null && _link != null) c.primeWeb(_link!);
          },
          onWebResourceError: (e) {
            if (!mounted || e.isForMainFrame == false) return;
            setState(() {
              _loading = false;
              _error = e.description;
            });
          },
        ),
      );
    wireDeskBridge(_web, context);
    wireFilePicker(_web);
    // 设置页改了外观要能立刻作用到这张网页上：登记进 controller，
    // 它会记住这段 JS 该往哪个 WebView 里灌。
    _link = WebLink(
      run: (js) => _web.runJavaScript(js),
      eval: (js) async {
        final r = await _web.runJavaScriptReturningResult(js);
        return r.toString();
      },
    );
    ThemeScope.maybeOf(context)?.attach(_link!);
    _web.loadRequest(Uri.parse(panelLoginUrl(widget.url)));
    widget.onState?.call(this);
  }

  @override
  void dispose() {
    if (_link != null) ThemeScope.maybeOf(context)?.detach(_link!);
    widget.onState?.call(null);
    super.dispose();
  }

  /// 返回键：先退网页里的上一层，退到头了返回 false，由壳决定怎么办。
  Future<bool> goBackInPage() async {
    try {
      if (await _web.canGoBack()) {
        await _web.goBack();
        return true;
      }
    } catch (_) {}
    return false;
  }

  void reload() {
    setState(() {
      _error = null;
      _loading = true;
    });
    _web.reload();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return EdgeBackCatcher(
      onBack: () {
        // 和返回键一条路：能退网页就退，退到头交给外层（切回卡片墙）。
        goBackInPage().then((gone) {
          if (!gone) widget.onLeave();
        });
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: _error != null
                ? _ErrorPane(message: _error!, onRetry: reload)
                : WebViewWidget(controller: _web),
          ),
          if (_loading)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(
                value: _progress == 0 ? null : _progress,
                minHeight: 2,
                backgroundColor: Colors.transparent,
                color: t.rose.withValues(alpha: 0.7),
              ),
            ),
        ],
      ),
    );
  }
}

class _ErrorPane extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorPane({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 34,
              color: t.wob.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 14),
            Text(
              '这一页没打开',
              style: serifStyle(t, size: 17, weight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: sansStyle(t, size: 12.5, color: t.wob, height: 1.55),
            ),
            const SizedBox(height: 18),
            Material(
              color: t.white,
              borderRadius: BorderRadius.circular(R.sm),
              child: InkWell(
                borderRadius: BorderRadius.circular(R.sm),
                onTap: onRetry,
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(R.sm),
                    border: Border.all(color: t.line),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '重新加载',
                    style: sansStyle(
                      t,
                      size: 13,
                      weight: FontWeight.w500,
                      color: t.roseDeep,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
