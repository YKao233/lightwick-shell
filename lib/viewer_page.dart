import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'api.dart';
import 'edge_back.dart';
import 'share_bridge.dart';
import 'theme.dart';
import 'theme_controller.dart';
import 'app_dock.dart';
import 'web_kit.dart';

/// 一个 HTML 页面的容器。壳只负责把网页装进来，网页本身一个字不改。
class ViewerPage extends StatefulWidget {
  final String title;
  final String url;

  /// 底栏当前选中哪一格；null 表示不画底栏（例如别的页面复用这个容器）。
  final int? current;

  /// 底栏点了哪一格。壳里打开的全屏卡片页要能直接切回对应页签。
  final void Function(int)? onPick;

  /// 底栏最后一格（小助手）。小助手叠在这一页上面打开，回来还停在原页。
  final VoidCallback? onAssistant;

  const ViewerPage({
    super.key,
    required this.title,
    required this.url,
    this.current,
    this.onPick,
    this.onAssistant,
  });

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  late final WebViewController _web;

  /// 和 WebTab 一样：登记进 ThemeController，设置页一改外观这里跟着变。
  WebLink? _link;

  double _progress = 0;
  bool _loading = true;
  String? _error;

  /// 页面自带顶栏（`<html data-shell-chrome="none">`）时，壳不画那条 48px：
  /// 返回交给系统手势，刷新交给页面自己；页面那边看到 `data-shell-bare` 就让出状态栏。
  bool _bare = false;

  Future<void> _readChrome() async {
    try {
      final r = await _web.runJavaScriptReturningResult(
        "document.documentElement.dataset.shellChrome||''",
      );
      final bare = r.toString().contains('none');
      if (!mounted || bare == _bare) return;
      setState(() => _bare = bare);
      if (bare) {
        await _web.runJavaScript(
          "document.documentElement.dataset.shellBare='1'",
        );
      }
    } catch (_) {}
  }

  /// 「返回手帐」类链接：网页里有不少页面的返回箭头在非嵌入环境下是 `location.assign('/')`，
  /// 也就是打开手帐首页。壳里如果让它加载，就变成「手帐里又套了一个手帐」，
  /// 顶栏还写着原来的页面名，看着就像串页了。这里拦下来，退回壳的首页。
  /// 判断逻辑在 web_kit.dart 里，和底栏那些网页页签共用一份。

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (req) {
            if (!isAppRootUrl(req.url)) return NavigationDecision.navigate;
            // 别在 WebView 里再开一个首页，退回壳自己的界面。
            WidgetsBinding.instance.addPostFrameCallback((_) => _leaveOnce());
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
            injectDeskShim(_web);
            _readChrome();
            final c = ThemeScope.maybeOf(context);
            if (c != null && _link != null) c.primeWeb(_link!);
          },
          onWebResourceError: (e) {
            if (!mounted) return;
            if (e.isForMainFrame == false) return;
            setState(() {
              _loading = false;
              _error = e.description;
            });
          },
        ),
      );
    wireDeskBridge(_web, context);
    wireFilePicker(_web);
    _link = WebLink(
      run: (js) => _web.runJavaScript(js),
      eval: (js) async {
        final r = await _web.runJavaScriptReturningResult(js);
        return r.toString();
      },
    );
    ThemeScope.maybeOf(context)?.attach(_link!);
    _web.loadRequest(Uri.parse(panelLoginUrl(widget.url)));
  }

  @override
  void dispose() {
    if (_link != null) ThemeScope.maybeOf(context)?.detach(_link!);
    super.dispose();
  }

  /// 返回 = 先让页面自己退一层（工程师面板 / 制程分析那类页面有 EngineerNav / ProcessNav），
  /// 再退网页历史，最后才离开这一页。
  /// 页面钩子返回 true 表示它自己已经处理了（比如从编辑态回到学习列表）。
  Future<bool> _pageHandledBack() async {
    try {
      final r = await _web.runJavaScriptReturningResult(
        "(function(){var n=window.EngineerNav||window.ProcessNav;"
        "if(!n||typeof n.back!=='function')return '';"
        "try{return String(n.back())}catch(_){return ''}})()",
      );
      return r.toString().replaceAll('"', '').trim() == 'true';
    } catch (_) {
      return false;
    }
  }

  /// 返回 = 先退页面自己那一层，再退网页历史，退到头了才回壳。
  /// 注意：这一步能“一次就退出去”全靠网页别再往历史里塞垃圾——
  /// 参考照片里那些分类芯片以前是真锚点，点几个就多几条历史。
  Future<void> _back() async {
    if (await _pageHandledBack()) return;
    // 有些页（工程师面板入口那种）加载后历史里就有多余条目，
    // goBack 只消耗掉一条、页面看上去纹丝不动，用户以为“没反应”。
    // 所以退之前先记下地址，退完比对：没变就说明这一条是空的，直接离开这一页。
    String before = '';
    try {
      before = await _web.currentUrl() ?? '';
    } catch (_) {}
    bool can = false;
    try {
      can = await _web.canGoBack();
    } catch (_) {}
    if (can) {
      try {
        await _web.goBack();
        await Future<void>.delayed(const Duration(milliseconds: 120));
        String after = '';
        try {
          after = await _web.currentUrl() ?? '';
        } catch (_) {}
        if (after != before) return;
      } catch (_) {}
    }
    _leaveOnce();
  }

  /// 真退出去。PopScope 平时拦着（目的是先退网页历史），
  /// 这里先把闸门放开再 pop，避免 pop → 拦截 → _back 来回绕。
  bool _allowPop = false;

  void _leave() {
    if (!mounted) return;
    if (!_allowPop) setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final nav = Navigator.of(context);
      if (nav.canPop()) nav.pop();
    });
  }

  void _leaveOnce() {
    if (_leaving) return;
    _leaving = true;
    _leave();
  }

  bool _leaving = false;

  /// 点底栏：先把壳的页签切过去，再按现有退场流程关掉全屏页。
  /// 不能直接 Navigator.pop，PopScope 会先拦一次去退网页历史。
  void _pickTab(int i) {
    widget.onPick?.call(i);
    _leaveOnce();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: EdgeBackCatcher(
        onBack: _back,
        child: Scaffold(
          backgroundColor: t.win,
          resizeToAvoidBottomInset: false,
          body: ViewerKeyboardLayout(
            dock: widget.onPick == null
                ? null
                : AppDock(
                    skin: HomeSkin.of(context),
                    current: widget.current,
                    onPick: _pickTab,
                    onAssistant: widget.onAssistant,
                  ),
            child: Column(
              children: [
                if (!_bare)
                  Container(
                    color: t.win,
                    child: SafeArea(
                      bottom: false,
                      child: SizedBox(
                        height: 48,
                        child: Row(
                          children: [
                            IconButton(
                              onPressed: _back,
                              icon: Icon(
                                Icons.arrow_back_ios_new_rounded,
                                size: 18,
                                color: t.ink,
                              ),
                              tooltip: '返回',
                            ),
                            Expanded(
                              child: Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: serifStyle(
                                  t,
                                  size: 15,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => _web.reload(),
                              icon: Icon(
                                Icons.refresh_rounded,
                                size: 20,
                                color: t.wob,
                              ),
                              tooltip: '刷新',
                            ),
                            const SizedBox(width: 4),
                          ],
                        ),
                      ),
                    ),
                  ),
                SizedBox(
                  height: 2,
                  child: _loading
                      ? LinearProgressIndicator(
                          value: _progress == 0 ? null : _progress,
                          minHeight: 2,
                          backgroundColor: Colors.transparent,
                          color: t.rose.withValues(alpha: 0.7),
                        )
                      : null,
                ),
                Expanded(
                  child: _error != null
                      ? _ErrorPane(
                          message: _error!,
                          onRetry: () {
                            setState(() {
                              _error = null;
                              _loading = true;
                            });
                            _web.reload();
                          },
                        )
                      : WebViewWidget(controller: _web),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Fullscreen viewer geometry. Scaffold leaves the window at full height so
/// the dock can stay at the screen edge, behind the moving keyboard.
class ViewerKeyboardLayout extends StatelessWidget {
  const ViewerKeyboardLayout({super.key, required this.child, this.dock});

  final Widget child;
  final Widget? dock;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final ime = media.viewInsets.bottom;
    final safeBottom = media.viewPadding.bottom;
    final dockHeight = dock == null ? 0.0 : AppDock.standardHeight + safeBottom;
    // Both layers start at the same edge: reserve the taller one, not their sum.
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          bottom: math.max(ime, dockHeight),
          child: MediaQuery.removeViewInsets(
            context: context,
            removeBottom: true,
            child: child,
          ),
        ),
        if (dock != null && ime < dockHeight)
          Positioned(
            left: 0,
            right: 0,
            bottom: ime,
            height: dockHeight - ime,
            child: ClipRect(
              child: OverflowBox(
                // Shave off the covered part without moving the dock itself.
                alignment: Alignment.topCenter,
                minHeight: dockHeight,
                maxHeight: dockHeight,
                child: ExcludeFocus(
                  excluding: ime > 0,
                  child: ExcludeSemantics(
                    excluding: ime > 0,
                    child: IgnorePointer(
                      ignoring: ime > 0,
                      child: MediaQuery(
                        data: media.copyWith(
                          padding: media.padding.copyWith(bottom: safeBottom),
                        ),
                        child: dock!,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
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
            _PillButton(label: '重新加载', onTap: onRetry),
          ],
        ),
      ),
    );
  }
}

class _PillButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _PillButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Material(
      color: t.white,
      borderRadius: BorderRadius.circular(R.sm),
      child: InkWell(
        borderRadius: BorderRadius.circular(R.sm),
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(R.sm),
            border: Border.all(color: t.line),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: sansStyle(
              t,
              size: 13,
              weight: FontWeight.w500,
              color: t.roseDeep,
            ),
          ),
        ),
      ),
    );
  }
}
