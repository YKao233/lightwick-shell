import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:pdfx/pdfx.dart';

import 'theme.dart';

/// 一个 PDF 页：壳自己渲染，不交给外部应用，也不塞进 WebView。
///
/// 为什么不走 WebView：Android 的 WebView 根本不渲染 PDF，点开只有一片白
/// 或者一条「下载」提示，看着像页面坏了。
///
/// 为什么先整份下载再打开：收藏夹的取文件接口在口令后面，WebView 那条路
/// 带不上 Cookie；而 pdfx 的 openData 要的就是一份完整字节。
/// 一般文档几百 KB 到几 MB，边下边显进度就够了。
class PdfPage extends StatefulWidget {
  final String title;
  final String url;

  /// 取文件时要带的头（收藏夹接口要 Cookie，见 api.dart 的 kPanelKey）。
  final Map<String, String> headers;

  /// 一进来落在第几页。
  final int initialPage;

  const PdfPage({
    super.key,
    required this.title,
    required this.url,
    this.headers = const <String, String>{},
    this.initialPage = 1,
  });

  @override
  State<PdfPage> createState() => _PdfPageState();
}

class _PdfPageState extends State<PdfPage> {
  PdfDocument? _doc;
  PdfControllerPinch? _ctl;

  bool _loading = true;
  double _progress = 0;
  String? _error;

  /// 当前页（跳页框拿它做默认值；顶栏那个数字走 pageListenable）。
  int _page = 1;
  int _pages = 0;

  @override
  void initState() {
    super.initState();
    _page = widget.initialPage;
    _open();
  }

  @override
  void dispose() {
    try {
      _ctl?.dispose();
    } catch (_) {}
    try {
      _doc?.close();
    } catch (_) {}
    super.dispose();
  }

  Future<void> _open() async {
    setState(() {
      _loading = true;
      _error = null;
      _progress = 0;
    });
    try {
      final bytes = await _fetch();
      if (!mounted) return;
      if (!_isPdf(bytes)) {
        throw '拿回来的不是 PDF —— 多半是登录页或者一段报错文字';
      }
      final doc = await PdfDocument.openData(bytes);
      if (!mounted) {
        await doc.close();
        return;
      }
      final total = doc.pagesCount;
      final start = widget.initialPage.clamp(1, total == 0 ? 1 : total);
      setState(() {
        _doc = doc;
        _pages = total;
        _page = start;
        _ctl = PdfControllerPinch(
          document: Future<PdfDocument>.value(doc),
          initialPage: start,
        );
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _plain(e);
      });
    }
  }

  Future<Uint8List> _fetch() async {
    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(widget.url));
      req.headers.addAll(widget.headers);
      final res = await client.send(req).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) {
        throw '服务器说 ${res.statusCode}';
      }
      final total = res.contentLength ?? 0;
      final builder = BytesBuilder(copy: false);
      var got = 0;
      await for (final chunk in res.stream) {
        builder.add(chunk);
        got += chunk.length;
        if (total > 0 && mounted) {
          final p = got / total;
          // 每 2% 刷一次，别让 setState 把下载拖慢
          if ((p - _progress).abs() > 0.02) setState(() => _progress = p);
        }
      }
      return builder.takeBytes();
    } finally {
      client.close();
    }
  }

  static bool _isPdf(Uint8List b) =>
      b.length > 4 && b[0] == 0x25 && b[1] == 0x50 && b[2] == 0x44 && b[3] == 0x46;

  /// 异常文字直接摊给用户看，但去掉 `Exception:` 这种吓人的前缀。
  static String _plain(Object e) =>
      e.toString().replaceFirst(RegExp(r'^(Exception|FormatException):\s*'), '');

  Future<void> _askPage() async {
    if (_pages <= 0) return;
    final input = TextEditingController(text: '$_page');
    final target = await showDialog<int>(
      context: context,
      builder: (c) {
        final ct = Tokens.of(c);
        return AlertDialog(
          backgroundColor: ct.panel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.lg)),
          title: Text(
            '翻到哪一页',
            style: serifStyle(ct, size: 17, weight: FontWeight.w600),
          ),
          content: TextField(
            controller: input,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            autofocus: true,
            style: sansStyle(ct, size: 15),
            decoration: InputDecoration(
              hintText: '1 – $_pages',
              hintStyle: sansStyle(ct, size: 14, color: ct.wob),
              enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: ct.line),
              ),
              focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: ct.rose),
              ),
            ),
            onSubmitted: (v) => Navigator.of(c).pop(int.tryParse(v.trim())),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(c).pop(),
              child: Text(
                '取消',
                style: sansStyle(ct, size: 13.5, color: ct.wob),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: ct.rose,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(R.md),
                ),
                minimumSize: const Size(72, 38),
              ),
              onPressed: () => Navigator.of(c).pop(int.tryParse(input.text.trim())),
              child: Text(
                '跳过去',
                style: sansStyle(
                  ct,
                  size: 13.5,
                  weight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        );
      },
    );
    if (!mounted) return;
    // 取消或输入了 0：什么都不做，顶栏那个数字不会变
    if (target == null || target <= 0) return;
    final n = target.clamp(1, _pages);
    setState(() => _page = n);
    await _ctl?.animateToPage(pageNumber: n);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Scaffold(
      backgroundColor: t.desk,
      body: Column(
        children: [
          Container(
            color: t.win,
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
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
                        style: serifStyle(t, size: 15, weight: FontWeight.w600),
                      ),
                    ),
                    if (_ctl != null) _pageChip(t),
                    const SizedBox(width: 10),
                  ],
                ),
              ),
            ),
          ),
          Expanded(child: _body(t)),
        ],
      ),
    );
  }

  Widget _pageChip(Tokens t) {
    return ValueListenableBuilder<int>(
      valueListenable: _ctl!.pageListenable,
      builder: (context, p, _) => Material(
        color: t.white,
        borderRadius: BorderRadius.circular(R.sm),
        child: InkWell(
          borderRadius: BorderRadius.circular(R.sm),
          onTap: _askPage,
          child: Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(R.sm),
              border: Border.all(color: t.line),
            ),
            alignment: Alignment.center,
            child: Text(
              '$p / $_pages',
              style: sansStyle(
                t,
                size: 12.5,
                weight: FontWeight.w500,
                color: t.roseDeep,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(Tokens t) {
    if (_loading) {
      return _LoadingPane(progress: _progress, title: widget.title);
    }
    if (_error != null) {
      return _FailPane(message: _error!, onRetry: _open);
    }
    return PdfViewPinch(
      controller: _ctl!,
      padding: 12,
      maxScale: 8,
      onPageChanged: (p) {
        if (mounted) _page = p;
      },
      backgroundDecoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      builders: PdfViewPinchBuilders<DefaultBuilderOptions>(
        options: const DefaultBuilderOptions(),
        documentLoaderBuilder: (_) => const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
        pageLoaderBuilder: (_) => const Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
        errorBuilder: (_, e) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              '这一页渲染不出来：$e',
              textAlign: TextAlign.center,
              style: sansStyle(t, size: 12.5, color: t.wob),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingPane extends StatelessWidget {
  final double progress;
  final String title;

  const _LoadingPane({required this.progress, required this.title});

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.picture_as_pdf_outlined,
              size: 34,
              color: t.wob.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 14),
            Text(
              '正在打开',
              style: serifStyle(t, size: 17, weight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: sansStyle(t, size: 12, color: t.wob),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: 150,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: progress > 0 ? progress : null,
                  minHeight: 3,
                  backgroundColor: t.line,
                  color: t.rose.withValues(alpha: 0.75),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              progress > 0 ? '${(progress * 100).round()}%' : '正在取文件…',
              style: sansStyle(t, size: 11.5, color: t.wob),
            ),
          ],
        ),
      ),
    );
  }
}

class _FailPane extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _FailPane({required this.message, required this.onRetry});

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
              Icons.picture_as_pdf_outlined,
              size: 34,
              color: t.wob.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 14),
            Text(
              '这份 PDF 没打开',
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
                    '再试一次',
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
