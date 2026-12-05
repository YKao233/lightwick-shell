import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'api.dart';
import 'theme.dart';

/// 收藏夹里的小笔记：服务端渲染成 HTML 片段，这里包一层页面样式再显示。
///
/// 从 B 站 / 小红书 / 浏览器剪藏下来的东西都存成 .md，直接当纯文本打开会是一坨
/// 符号，所以必须走 /api/vault/md 那条渲染接口，和网页版看到的是同一份结果。
class VaultDocPage extends StatefulWidget {
  const VaultDocPage({super.key, required this.name});

  final String name;

  @override
  State<VaultDocPage> createState() => _VaultDocPageState();
}

class _VaultDocPageState extends State<VaultDocPage> {
  final _api = HandApi();
  WebViewController? _web;
  VaultDoc? _doc;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final doc = await _api.vaultMarkdown(widget.name);
      if (!mounted) return;
      final c = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.disabled)
        ..setBackgroundColor(const Color(0xFFFFFFFF))
        ..loadHtmlString(_shell(doc));
      setState(() {
        _doc = doc;
        _web = c;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  /// 外层样式照网页版 .mdview 那一套：纸白底、紫调引用、图片圆角。
  String _shell(VaultDoc doc) {
    return '''<!doctype html>
<html lang="zh"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=3">
<style>
  :root{--ink:#29262D;--muted:#6F6B77;--lav:#8D6BB8;--lav-soft:#F1EAF7;--line:#EDE9F1}
  *{box-sizing:border-box}
  body{margin:0;padding:18px 18px 40px;background:#FFF;color:var(--ink);
       font:15px/1.78 -apple-system,"PingFang SC","Noto Sans CJK SC",system-ui,sans-serif;
       -webkit-text-size-adjust:100%;word-wrap:break-word}
  h1,h2,h3,h4{line-height:1.45;margin:22px 0 8px;font-weight:650}
  h1{font-size:21px} h2{font-size:18px} h3{font-size:16px} h4{font-size:14.5px;color:var(--muted)}
  h1:first-child,h2:first-child{margin-top:4px}
  p{margin:10px 0}
  ul,ol{margin:9px 0 9px 20px;padding:0}
  li{margin:5px 0}
  img{max-width:100%;height:auto;border-radius:10px;margin:12px 0;display:block}
  a{color:var(--lav);text-decoration:none}
  blockquote{margin:12px 0;padding:10px 14px;background:var(--lav-soft);border-radius:10px;color:#4A4453}
  blockquote p:first-child{margin-top:0} blockquote p:last-child{margin-bottom:0}
  code{background:rgba(0,0,0,.05);padding:1px 5px;border-radius:5px;font-size:13px;
       font-family:ui-monospace,Menlo,Consolas,monospace}
  pre{background:rgba(0,0,0,.045);padding:12px 14px;border-radius:10px;overflow:auto}
  pre code{background:none;padding:0}
  hr{border:0;border-top:1px solid var(--line);margin:20px 0}
  table{border-collapse:collapse;width:100%;margin:12px 0;font-size:13.5px}
  th,td{border:1px solid var(--line);padding:7px 9px;text-align:left}
  th{background:rgba(0,0,0,.03)}
</style></head><body>${doc.html}</body></html>''';
  }

  @override
  Widget build(BuildContext context) {
    final skin = HomeSkin.of(context);
    final t = Tokens.of(context);
    final title = widget.name.replaceAll(RegExp(r'\.(md|markdown)$'), '');

    return Scaffold(
      backgroundColor: skin.desk,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, size: 20),
                    color: skin.ink,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sansStyle(t,
                          size: 14.5, weight: FontWeight.w600, color: skin.ink),
                    ),
                  ),
                  if (_doc != null && _doc!.link.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.open_in_new, size: 18),
                      color: skin.muted,
                      tooltip: '原文',
                      onPressed: () => _web?.loadRequest(Uri.parse(_doc!.link)),
                    ),
                ],
              ),
            ),
            Expanded(child: _body(skin, t)),
          ],
        ),
      ),
    );
  }

  Widget _body(HomeSkin skin, Tokens t) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('这篇笔记读不出来：$_error',
              style: sansStyle(t, size: 13, color: skin.muted)),
        ),
      );
    }
    final web = _web;
    if (web == null) {
      return const Center(
        child: SizedBox(
            width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(0),
      child: WebViewWidget(controller: web),
    );
  }
}
