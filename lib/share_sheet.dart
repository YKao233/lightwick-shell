import 'dart:io';

import 'package:flutter/material.dart';

import 'share_bridge.dart';
import 'theme.dart';

/// 分享进来时弹的那一层：**一律存进收藏夹**。
/// 文字/链接写成「分享-…md」让服务端去抓正文，图片直接落进收藏夹。
/// 返回 true 表示存成功了。
Future<bool> showShareSheet(BuildContext context, IncomingShare share) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x66000000),
    builder: (_) => _ShareSheet(share: share),
  );
  return saved == true;
}

class _ShareSheet extends StatefulWidget {
  final IncomingShare share;
  const _ShareSheet({required this.share});

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  late final TextEditingController _title;
  late final TextEditingController _body;
  bool _busy = false;
  String? _status;
  String? _error;

  IncomingShare get _share => widget.share;

  @override
  void initState() {
    super.initState();
    final defaultTitle = _share.isImages
        ? '分享的图片 · ${ShareSaver.dateStamp()}'
        : _share.suggestedTitle.isNotEmpty
        ? _share.suggestedTitle
        : ShareSaver.clipTitleFor(_share.subject, _share.text);
    _title = TextEditingController(text: defaultTitle);
    _body = TextEditingController(text: _share.text);
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _status = _share.files.isNotEmpty ? '正在传进收藏夹…' : '正在存进收藏夹…';
    });
    try {
      if (_share.files.isNotEmpty) {
        final paths = await _saveFiles();
        if (!mounted) return;
        await _finishSaved(
          paths,
          '已存进收藏夹 · ${_share.files.length}'
          '${_share.isImages ? ' 张图' : ' 个文件'}',
        );
        return;
      }
      final title = _title.text.trim();
      final body = _body.text.trim();
      if (title.isEmpty && body.isEmpty) {
        setState(() {
          _busy = false;
          _status = null;
          _error = '标题和正文都是空的，没什么可存。';
        });
        return;
      }
      final res = await ShareSaver.saveSharedText(
        title: title,
        body: body,
        subject: _share.subject,
      );
      if (!mounted) return;
      final extra = '${res['clipped'] ?? ''}'.isNotEmpty
          ? '正文已剪下来'
          : '${res['linkPending'] ?? ''}'.isNotEmpty
          ? '正文没抓到，留成待读'
          : '';
      await _finishSaved([
        '${res['path'] ?? ''}',
      ], extra.isEmpty ? '已存进收藏夹' : '已存进收藏夹 · $extra');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = null;
        _error = ShareSaver.friendly(e);
      });
    }
  }

  /// 分享过来的文件一律落进收藏夹：图片、视频、PDF 走同一条路。
  /// 名字沿用系统给的显示名（壳在缓存里已经起好了），没有就用「分享-时间-N」。
  /// 返回服务端给的落盘路径（有几张就有几条），存完拿去放剪贴板。
  Future<List<String>> _saveFiles() async {
    final stamp = ShareSaver.stampNow();
    final paths = <String>[];
    for (var i = 0; i < _share.files.length; i++) {
      if (!mounted) return paths;
      final path = _share.files[i];
      setState(() => _status = '正在传 ${i + 1}/${_share.files.length}…');
      var lastPct = -1;
      final res = await ShareSaver.uploadFileToVault(
        File(path),
        name: _vaultName(path, i, stamp),
        onProgress: (p) {
          final pct = (p * 100).round();
          if (!mounted || pct == lastPct) return;
          lastPct = pct;
          setState(
            () => _status = '正在传 ${i + 1}/${_share.files.length} · $pct%',
          );
        },
      );
      final saved = '${res['path'] ?? ''}'.trim();
      if (saved.isNotEmpty) paths.add(saved);
    }
    return paths;
  }

  /// 存完的收尾：路径进剪贴板，再说一句存哪儿了。
  /// 复制失败不算存失败——东西已经在收藏夹里，只是这一下没带上路径。
  Future<void> _finishSaved(List<String> paths, String base) async {
    final copied = await ShareSaver.copyVaultPaths(paths);
    if (!mounted) return;
    final hasPath = paths.any((p) => p.trim().isNotEmpty);
    final tail = !hasPath
        ? ''
        : copied > 1
        ? ' · $copied 条路径已复制'
        : copied == 1
        ? ' · 路径已复制'
        : ' · 路径没复制上';
    showShellToast(context, '$base$tail');
    Navigator.of(context).pop(true);
  }

  static String _vaultName(String path, int index, String stamp) {
    final base = path.split('/').last.trim();
    if (base.isEmpty || base.startsWith('img-')) {
      final dot = path.lastIndexOf('.');
      final ext = dot < 0 ? '' : path.substring(dot).toLowerCase();
      return '分享-$stamp-${index + 1}$ext';
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    final skin = HomeSkin.of(context);
    final t = Tokens.of(context);
    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: keyboard),
      child: Container(
        decoration: BoxDecoration(
          color: skin.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(R.xl)),
          border: Border(top: BorderSide(color: skin.line)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: skin.line,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '存进收藏夹',
                            style: serifStyle(t, size: 19, color: skin.ink),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _share.files.isNotEmpty
                                ? _share.isImages
                                      ? '别的 App 分享了 ${_share.files.length} 张图片'
                                      : '别的 App 分享了 ${_share.files.length} 个文件'
                                : _share.source == 'clipboard'
                                ? '剪贴板里复制了一个链接 · 存了会顺手把正文剪下来'
                                : '别的 App 分享了一段内容 · 有链接会顺手把正文剪下来',
                            style: sansStyle(t, size: 11.5, color: skin.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _busy
                          ? null
                          : () => Navigator.of(context).pop(false),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: skin.muted,
                      ),
                      tooltip: '关掉',
                    ),
                  ],
                ),
                if (_share.isImages) ...[
                  const SizedBox(height: 12),
                  _Thumbs(files: _share.files, skin: skin),
                  if (_share.failed > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '有 ${_share.failed} 张没读出来，已经跳过。',
                        style: sansStyle(t, size: 11.5, color: skin.muted),
                      ),
                    ),
                ] else if (_share.files.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _FileList(files: _share.files, skin: skin),
                  if (_share.failed > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '有 ${_share.failed} 个没读出来，已经跳过。',
                        style: sansStyle(t, size: 11.5, color: skin.muted),
                      ),
                    ),
                ],
                if (_share.files.isEmpty) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _title,
                    enabled: !_busy,
                    maxLength: 80,
                    style: sansStyle(t, size: 14, color: skin.ink),
                    decoration: _decoration(
                      context,
                      label: '标题',
                      hint: '给这条起个名字',
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _body,
                    enabled: !_busy,
                    minLines: 3,
                    maxLines: 6,
                    keyboardType: TextInputType.multiline,
                    style: sansStyle(
                      t,
                      size: 14,
                      color: skin.ink,
                      height: 1.55,
                    ),
                    decoration: _decoration(
                      context,
                      label: '正文',
                      hint: '分享过来的文字',
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (_status != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.6,
                            color: skin.purple,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _status!,
                          style: sansStyle(t, size: 11.5, color: skin.muted),
                        ),
                      ],
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _error!,
                      style: sansStyle(
                        t,
                        size: 12,
                        color: const Color(0xFFB56857),
                        height: 1.5,
                      ),
                    ),
                  ),
                _PrimaryButton(
                  label: _busy
                      ? '正在存…'
                      : _share.files.isNotEmpty
                      ? '存进收藏夹（${_share.files.length}${_share.isImages ? ' 张图' : ' 个文件'}）'
                      : '存进收藏夹',
                  skin: skin,
                  onTap: _busy ? null : _save,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _decoration(
    BuildContext context, {
    required String label,
    required String hint,
  }) {
    final skin = HomeSkin.of(context);
    final t = Tokens.of(context);
    return InputDecoration(
      labelText: label,
      hintText: hint,
      counterText: '',
      isDense: true,
      filled: true,
      fillColor: skin.desk,
      labelStyle: sansStyle(t, size: 12, color: skin.muted),
      hintStyle: sansStyle(t, size: 13, color: skin.muted),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(R.sm),
        borderSide: BorderSide(color: skin.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(R.sm),
        borderSide: BorderSide(color: skin.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(R.sm),
        borderSide: BorderSide(color: skin.purple.withValues(alpha: 0.7)),
      ),
    );
  }
}

/// 视频 / PDF / 文档：一行一个，图标 + 名字 + 大小。
class _FileList extends StatelessWidget {
  final List<String> files;
  final HomeSkin skin;
  const _FileList({required this.files, required this.skin});

  static const _max = 3;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final show = files.take(_max).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final path in show)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
              decoration: BoxDecoration(
                color: skin.desk,
                borderRadius: BorderRadius.circular(R.sm),
                border: Border.all(color: skin.line),
              ),
              child: Row(
                children: [
                  Icon(_iconOf(path), size: 20, color: skin.purpleInk),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      path.split('/').last,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sansStyle(t, size: 13, color: skin.ink),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _sizeOf(path),
                    style: sansStyle(t, size: 11.5, color: skin.muted),
                  ),
                ],
              ),
            ),
          ),
        if (files.length > show.length)
          Text(
            '还有 ${files.length - show.length} 个',
            style: sansStyle(t, size: 11.5, color: skin.muted),
          ),
      ],
    );
  }

  static IconData _iconOf(String path) {
    final n = path.toLowerCase();
    if (RegExp(r'\.(mp4|mov|mkv|webm|3gp|avi)$').hasMatch(n)) {
      return Icons.movie_outlined;
    }
    if (RegExp(r'\.(mp3|m4a|wav|flac|ogg|aac)$').hasMatch(n)) {
      return Icons.audiotrack_outlined;
    }
    if (n.endsWith('.pdf')) return Icons.picture_as_pdf_outlined;
    if (RegExp(r'\.(docx?|txt|md)$').hasMatch(n)) {
      return Icons.description_outlined;
    }
    return Icons.insert_drive_file_outlined;
  }

  static String _sizeOf(String path) {
    try {
      final bytes = File(path).lengthSync();
      if (bytes >= 1024 * 1024) {
        return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
      }
      return '${(bytes / 1024).round().clamp(1, 99999)} KB';
    } catch (_) {
      return '';
    }
  }
}

class _Thumbs extends StatelessWidget {
  final List<String> files;
  final HomeSkin skin;
  const _Thumbs({required this.files, required this.skin});

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final show = files.take(4).toList(growable: false);
    return SizedBox(
      height: 66,
      child: Row(
        children: [
          for (var i = 0; i < show.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(R.sm),
                child: Container(
                  width: 66,
                  height: 66,
                  color: skin.desk,
                  child: Image.file(
                    File(show[i]),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.broken_image_outlined,
                      size: 18,
                      color: skin.muted,
                    ),
                  ),
                ),
              ),
            ),
          if (files.length > show.length)
            Container(
              width: 66,
              height: 66,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: skin.desk,
                borderRadius: BorderRadius.circular(R.sm),
                border: Border.all(color: skin.line),
              ),
              child: Text(
                '+${files.length - show.length}',
                style: sansStyle(
                  t,
                  size: 13,
                  weight: FontWeight.w600,
                  color: skin.muted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  final String label;
  final HomeSkin skin;
  final VoidCallback? onTap;

  const _PrimaryButton({
    required this.label,
    required this.skin,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Material(
      color: onTap == null
          ? skin.purpleSoft
          : Color.alphaBlend(skin.purple.withValues(alpha: 0.92), skin.card),
      borderRadius: BorderRadius.circular(R.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(R.md),
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          child: Text(
            label,
            style: sansStyle(
              t,
              size: 14,
              weight: FontWeight.w600,
              color: Colors.white,
              letterSpacing: 0.4,
            ),
          ),
        ),
      ),
    );
  }
}
