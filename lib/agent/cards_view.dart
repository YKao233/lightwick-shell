import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../theme.dart';
import 'agent_material.dart';
import 'cards.dart';

/// 卡片画在对话里，样子沿用「心声岛」这套材质：磨砂底、同一族圆角、
/// 衬线标题 + 无衬线正文，不另起一套样式。
///
/// 选择卡的选项、确认键都做成 44 高的整行，指头点得准；点过之后
/// 卡面留在原位但不再响应（历史里也一样）。
class HandCardView extends StatefulWidget {
  const HandCardView({
    super.key,
    required this.card,
    required this.baseUrl,
    required this.token,
    this.answered = false,
    this.onPick,
    this.onMessage,
    this.enableWebView = true,
  });

  final HandCard card;
  final String baseUrl;
  final String token;

  /// 历史里重画时置 true：选项变灰，确认键不再出现。
  final bool answered;
  final void Function(HandCard card, HandCardOption option)? onPick;
  final void Function(String text)? onMessage;

  /// 测试里没有平台视图，关掉它只画标题和提示。
  final bool enableWebView;

  @override
  State<HandCardView> createState() => _HandCardViewState();
}

/// 卡片在对话里显示多高：收着最多 [collapsedCardHeight]，整张放开就照网页
/// 报的内容高度给，再长也交给外层对话列表滚——WebView 嵌在列表里抢手势，
/// 别指望它自己滚。
const double collapsedCardHeight = 380;
const double maxCardHeight = 4000;

@visibleForTesting
double cardShownHeight(double contentH, bool expanded) {
  if (contentH <= 0) return 220;
  if (expanded) return contentH.clamp(220.0, maxCardHeight);
  return contentH.clamp(220.0, collapsedCardHeight);
}

class _HandCardViewState extends State<HandCardView> {
  int _picked = -1;
  WebViewController? _web;
  double _contentH = 0;
  bool _expanded = false;
  bool _customOpen = false;
  final TextEditingController _custom = TextEditingController();

  bool get _canUseWebView {
    if (!widget.enableWebView) return false;
    if (kIsWeb) return false;
    try {
      return !Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return true;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.card.isFree && _canUseWebView) _bootFreeCard();
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant HandCardView old) {
    super.didUpdateWidget(old);
    if (old.card.id != widget.card.id && widget.card.isFree) {
      _web = null;
      _contentH = 0;
      _expanded = false;
      if (_canUseWebView) _bootFreeCard();
    }
  }

  void _bootFreeCard() {
    final base = widget.baseUrl.endsWith('/')
        ? widget.baseUrl
        : '${widget.baseUrl}/';
    final controller = WebViewController();
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel('HanaCard', onMessageReceived: _onBridge)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) => _injectBridge(controller, _skinCss(context)),
          onNavigationRequest: (req) {
            final uri = Uri.tryParse(req.url);
            if (uri != null && (uri.scheme == 'hcard' || uri.scheme == 'about')) {
              if (uri.scheme == 'hcard' && uri.host == 'send') {
                final text = uri.queryParameters['text'] ?? '';
                if (text.trim().isNotEmpty) widget.onMessage?.call(text.trim());
              }
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(Uri.parse('${base}api/cards/${widget.card.id}'));
    if (mounted) setState(() => _web = controller);
    _web = controller;
  }

  /// 卡片页本来是往网页的父窗口 postMessage；在 WebView 里没有父窗口，
  /// 把 postMessage 接到原生通道上，高度和「回话」就都通了。
  /// 把当前皮肤倒进卡片页：HDS 规则 2——嵌入页 html/body 透明，背景/墨色/强调色
  /// 一律从外壳注入，卡片不再写死 #faf8f5 / #9274ba，换肤时整张卡跟着变。
  String _skinCss(BuildContext context) {
    final s = ConduitSkin.of(context);
    String hex(Color c) =>
        '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    // 卡片的强调色用 heart（粉）——Conduit 里它就是「卡片/记忆条上的品牌色」；
    // s.accent 是近黑，做 h2 竖线、链接会显得脏。
    final a = s.heart;
    final rule = [
      '--accent: ${hex(a)}',
      '--accent-hover: ${hex(a)}',
      // rgba(…) 的 0-255 分量：Flutter 3.27+ 的 Color.r/g/b 是 0-1 的 double
      '--accent-light: rgba(${(a.r * 255).round()}, ${(a.g * 255).round()}, ${(a.b * 255).round()}, 0.10)',
      '--bg: ${hex(s.canvas)}',
      '--bg-card: ${hex(s.incoming)}',
      '--bg-deep: ${hex(s.quote)}',
      '--text: ${hex(s.ink)}',
      '--text-muted: ${hex(s.muted)}',
      '--text-light: ${hex(s.muted)}',
      '--border: ${hex(s.line)}',
      '--radius-card: 16px',
    ].join('; ');
    return ':root{ $rule; }';
  }

  /// 卡片页本来是往网页的父窗口 postMessage；在 WebView 里没有父窗口，
  /// 把 postMessage 接到原生通道上，高度和「回话」就都通了。皮肤先注入再挂桥。
  void _injectBridge(WebViewController controller, String skinCss) {
    final js = '''
(function(){
  if (!document.getElementById('hana-skin')) {
    var st = document.createElement('style');
    st.id = 'hana-skin';
    st.textContent = ${jsonEncode(skinCss)};
    document.head.appendChild(st);
  }
  if (window.__hanaBridged) return;
  window.__hanaBridged = 1;
  var post = function(m){
    try { HanaCard.postMessage(JSON.stringify(m)); } catch (e) {}
  };
  var native = window.postMessage ? window.postMessage.bind(window) : null;
  window.parent = window;
  window.postMessage = function(m, o, t){
    if (m && typeof m === 'object' && m.type) { post(m); return; }
    if (native) return native(m, o, t);
  };
  post({type: 'hana-card-size', height: document.documentElement.scrollHeight});
})();
''';
    controller.runJavaScript(js);
  }

  void _onBridge(JavaScriptMessage msg) {
    Map data;
    try {
      final raw = jsonDecode(msg.message);
      if (raw is! Map) return;
      data = raw;
    } catch (_) {
      return;
    }
    switch (data['type']) {
      case 'hana-card-size':
        final h = (data['height'] as num?)?.toDouble() ?? 0;
        if (h <= 0) return;
        if ((h - _contentH).abs() > 12 && mounted) {
          setState(() => _contentH = h);
        }
      case 'hana-card':
        final text = (data['text'] ?? '').toString().trim();
        if (text.isNotEmpty) widget.onMessage?.call(text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ConduitSkin.of(context);
    final t = Tokens.of(context);
    // FilledButton 会用自己的 textStyle 盖掉 DefaultTextStyle，字体族会丢，
    // 中文就变成方框；这里把上层正在用的字体族接过来。
    final family = DefaultTextStyle.of(context).style.fontFamily;
    final card = widget.card;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: s.surface(s.quote, R.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (card.badge.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: s.incoming,
                  borderRadius: BorderRadius.circular(R.sm),
                ),
                child: Text(
                  card.badge,
                  style: sansStyle(
                    t,
                    size: 11,
                    color: s.muted,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          Text(
            card.title,
            style: sansStyle(
              t,
              size: 15,
              weight: FontWeight.w600,
              height: 1.3,
            ),
          ),
          if (card.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(card.note, style: s.detail(context)),
            ),
          if (card.isFree) _freeBody(s, t),
          if (card.hasOptions) _choiceBody(s, t, family),
          if (card.hint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                card.hint,
                style: sansStyle(t, size: 11, color: s.muted, height: 1.45),
              ),
            ),
        ],
      ),
    );
  }

  Widget _freeBody(ConduitSkin s, Tokens t) {
    final web = _web;
    if (!_canUseWebView || web == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          '这张图在手机上打不开，去网页版看吧',
          style: sansStyle(t, size: 12, color: s.muted),
        ),
      );
    }
    final shown = cardShownHeight(_contentH, _expanded);
    final clipped = _contentH > shown + 8;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(R.md),
            child: SizedBox(
              height: shown,
              child: WebViewWidget(controller: web),
            ),
          ),
          if (clipped || _expanded)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: SizedBox(
                height: 40,
                width: double.infinity,
                child: TextButton(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.centerLeft,
                  ),
                  child: Text(
                    _expanded ? '收起这张卡片' : '展开整张卡片',
                    style: sansStyle(
                      t,
                      size: 12,
                      color: s.muted,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _choiceBody(ConduitSkin s, Tokens t, String? family) {
    final card = widget.card;
    final locked = widget.answered;
    final chosen = _picked >= 0 && _picked < card.options.length
        ? card.options[_picked]
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < card.options.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: _option(s, t, i, card.options[i], locked),
            ),
          if (!locked && card.allowCustom) _customRow(s, t, family),
          if (!locked)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: SizedBox(
                width: double.infinity,
                height: ConduitSkin.target,
                child: FilledButton(
                  onPressed: chosen == null
                      ? null
                      : () => widget.onPick?.call(card, chosen),
                  style: FilledButton.styleFrom(
                    backgroundColor: s.ink,
                    disabledBackgroundColor: s.incoming,
                    foregroundColor: s.canvas,
                    disabledForegroundColor: s.muted,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(R.md),
                    ),
                    textStyle: sansStyle(
                      t,
                      size: 14,
                      weight: FontWeight.w600,
                    ).copyWith(fontFamily: family),
                  ),
                  child: Text(
                    card.confirm.isEmpty ? '就这张' : card.confirm,
                    style: sansStyle(
                      t,
                      size: 14,
                      weight: FontWeight.w600,
                      color: chosen == null ? s.muted : s.canvas,
                    ).copyWith(fontFamily: family),
                  ),
                ),
              ),
            ),
          if (!locked && card.allowSkip)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: SizedBox(
                width: double.infinity,
                height: ConduitSkin.target,
                child: TextButton(
                  onPressed: () => widget.onMessage?.call(card.skipMessage),
                  style: TextButton.styleFrom(
                    foregroundColor: s.muted,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(R.md),
                    ),
                    textStyle: sansStyle(
                      t,
                      size: 13,
                    ).copyWith(fontFamily: family),
                  ),
                  child: const Text('不回答'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 「其他回答」：收起时是一行虚线，点开变成输入框 + 提交。
  /// 选项常常盖不全，缺这条路就只能干看着。
  Widget _customRow(ConduitSkin s, Tokens t, String? family) {
    final card = widget.card;
    if (!_customOpen) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SizedBox(
          height: ConduitSkin.target,
          child: OutlinedButton(
            onPressed: () => setState(() => _customOpen = true),
            style: OutlinedButton.styleFrom(
              foregroundColor: s.ink,
              side: BorderSide(color: s.line),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(R.md),
              ),
              textStyle: sansStyle(
                t,
                size: 13,
              ).copyWith(fontFamily: family),
            ),
            child: const Text('其他回答'),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _custom,
              autofocus: true,
              maxLength: 60,
              maxLines: 2,
              minLines: 1,
              style: sansStyle(t, size: 14).copyWith(fontFamily: family),
              decoration: InputDecoration(
                hintText: '自己写一句',
                hintStyle: sansStyle(
                  t,
                  size: 13,
                  color: s.muted,
                ).copyWith(fontFamily: family),
                counterText: '',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(R.md),
                  borderSide: BorderSide(color: s.line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(R.md),
                  borderSide: BorderSide(color: s.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(R.md),
                  borderSide: BorderSide(color: s.ink, width: 1.2),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 44,
            child: FilledButton(
              onPressed: () {
                final text = _custom.text.trim();
                if (text.isEmpty) return;
                widget.onMessage?.call(card.customMessage(text));
              },
              style: FilledButton.styleFrom(
                backgroundColor: s.ink,
                foregroundColor: s.canvas,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(R.md),
                ),
                textStyle: sansStyle(
                  t,
                  size: 13,
                  weight: FontWeight.w600,
                ).copyWith(fontFamily: family),
              ),
              child: const Text('提交'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _option(
    ConduitSkin s,
    Tokens t,
    int i,
    HandCardOption option,
    bool locked,
  ) {
    final selected = _picked == i;
    final dim = locked && !selected;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(R.md),
        onTap: locked
            ? null
            : () => setState(() => _picked = i),
        child: Container(
          constraints: const BoxConstraints(minHeight: ConduitSkin.target),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? s.quote : Colors.transparent,
            borderRadius: BorderRadius.circular(R.md),
            border: Border.all(
              color: selected ? s.ink : s.line,
              width: selected ? 1.2 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      option.label,
                      style: sansStyle(
                        t,
                        size: 14,
                        color: dim ? s.muted : s.ink,
                        weight: selected ? FontWeight.w600 : FontWeight.w400,
                        height: 1.35,
                      ),
                    ),
                    if (option.hint.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          option.hint,
                          style: sansStyle(
                            t,
                            size: 11.5,
                            color: s.muted,
                            height: 1.4,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (selected)
                Icon(Icons.check_circle_outline, size: 18, color: s.ink),
            ],
          ),
        ),
      ),
    );
  }
}
