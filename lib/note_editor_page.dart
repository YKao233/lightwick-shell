import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'api.dart';
import 'note_ink.dart';
import 'note_local.dart';
import 'note_md.dart';
import 'theme.dart';

/// 手机版便笺编辑器：内核 appflowy_editor，正文仍存原来那份 markdown。
///
/// 界面照网页那张纸：米黄纸面、顶上一行日期、正文行距、页脚一只小狗 + 一排工具。
/// 图片在 markdown 里是 `/api/note/image/xxx.jpg`（相对），显示时补成绝对地址，
/// 存回去再剥掉——网页端和桌面端读到的东西一个字节都不变。
class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({
    super.key,
    this.noteId,
    this.title = '',
    this.body = '',
    this.date = '',
    this.time = '',
    this.rev,
    this.unsynced = false,
  });

  final String? noteId;
  final String title;
  final String body;
  final String date;
  final String time;
  final int? rev;

  /// 这回打开用的是本机底稿（服务端那一版没存上去），进来先补一次保存。
  final bool unsynced;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  late final EditorState _editor;
  late final EditorScrollController _scroll;
  late final TextEditingController _title;
  StreamSubscription? _changes;
  Timer? _debounce;

  String _id = '';
  String _date = '';
  String _time = '';
  int? _rev;
  bool _dirty = false;
  bool _saving = false;
  bool _synced = true;
  bool _pending = false;
  int _retryCount = 0;
  Timer? _retry;
  String? _error;
  String _state = '';

  /// 渲染器表和编辑器样式都缓存住。之前每次 build 现造：保存状态一变
  /// （还没存 → 存着… → 已保存）整棵树就换一套，图片块的 State 跟着重建。
  late final Map<String, BlockComponentBuilder> _builders = _makeBuilders();
  EditorStyle? _styleLight;
  EditorStyle? _styleDark;

  @override
  void initState() {
    super.initState();
    _id = widget.noteId ?? '';
    _date = widget.date;
    _time = widget.time;
    _rev = widget.rev;
    _title = TextEditingController(text: widget.title);

    _editor = EditorState(document: NoteMd.parse(_absImage(widget.body)));
    _editor.selection = Selection.collapsed(Position(path: [0]));
    // 选区的浮条和正文共用一个滚动控制器：一滚就先收起浮条，免得它停在原地。
    _scroll = EditorScrollController(editorState: _editor);
    _applyImageSizes();
    _changes = _editor.transactionStream.listen((_) => _markDirty());
    if (widget.unsynced) {
      _dirty = true;
      _synced = false;
      _state = '草稿（未同步）';
      _schedule(400);
    } else {
      _state = widget.noteId == null ? '' : '已保存';
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _retry?.cancel();
    _changes?.cancel();
    _scroll.dispose();
    _title.dispose();
    super.dispose();
  }

  String _absImage(String md) =>
      md.replaceAll('](/api/note/', '](${kBaseUrl}api/note/');

  String _relImage(String md) =>
      md.replaceAll('](${kBaseUrl}api/note/', '](/api/note/');

  void _markDirty() {
    _schedule();
    if (!_dirty || _state != '还没存') {
      setState(() {
        _dirty = true;
        _state = '还没存';
      });
    }
  }

  void _schedule([int ms = 1200]) {
    _debounce?.cancel();
    _debounce = Timer(Duration(milliseconds: ms), () => _save(auto: true));
  }

  /// markdown 里存不下图片尺寸（只有 `![](url)`），而图片块要等解码完才知道多高：
  /// 解码前那块是空的，解码完突然撑开，下面的字就被顶下去。插图时把 h/w 记进
  /// `image-ratios.json`，读便笺时按它把 height 补进 node，位置就先占住了。
  void _applyImageSizes() {
    final pending = <Node>[];
    void walk(Node node) {
      if (node.type == ImageBlockKeys.type) {
        final url = node.attributes[ImageBlockKeys.url];
        final h = (node.attributes[ImageBlockKeys.height] as num?)?.toDouble();
        if (url is String && (h == null || h <= 0)) {
          final r = NoteLocal.ratioOf(url);
          if (r != null) {
            _setImageHeight(node, r);
          } else {
            pending.add(node);
          }
        }
      }
      for (final child in node.children) {
        walk(child);
      }
    }

    walk(_editor.document.root);
    if (pending.isEmpty) return;

    // 老便笺里的图没记高度：量一次比例，记进缓存，把块的高度定下来。
    // 高度一定，图片块就不会再随「图还没解码出来」忽高忽低。
    // 量一次要下一张图，所以等页面先稳下来，再一张一张来 —— 不然会和
    // 打开便笺本身的请求抢那几条连接，返回列表也跟着慢。
    Timer(const Duration(milliseconds: 900), () async {
      for (final node in pending) {
        if (!mounted) return;
        final url = node.attributes[ImageBlockKeys.url];
        if (url is! String) continue;
        final r = NoteLocal.ratioOf(url) ?? await _measureRatio(url);
        if (r == null) continue;
        NoteLocal.putRatio(url, r);
        _setImageHeight(node, r);
      }
    });
  }

  void _setImageHeight(Node node, double ratio) {
    if (!mounted) return;
    final w =
        (node.attributes[ImageBlockKeys.width] as num?)?.toDouble() ?? 240;
    node.updateAttributes({ImageBlockKeys.height: w * ratio});
  }

  /// 只解码到 480 宽再取比例：够准，又不用把 2000+ 宽的原图整张铺进内存。
  Future<double?> _measureRatio(String url) async {
    const conf = ImageConfiguration.empty;
    final stream = ResizeImage(NetworkImage(url), width: 480).resolve(conf);
    final c = Completer<double?>();
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        final w = info.image.width;
        stream.removeListener(listener);
        c.complete(w <= 0 ? null : info.image.height / w);
      },
      onError: (e, s) {
        stream.removeListener(listener);
        c.complete(null);
      },
    );
    stream.addListener(listener);
    return c.future;
  }

  /// 存一次：先落本机、再走网络。本机那步几毫秒，网络那步可能十几秒，
  /// 状态文案跟着先落地的那步走，不再用一个转圈顶着一整趟往返。
  Future<void> _save({bool auto = false}) async {
    if (_saving) {
      // 上一趟还在飞。这次改动不能就这么丢了——飞完再存一遍。
      _pending = true;
      return;
    }
    final draftKey = NoteLocal.draftKey(_id);
    final body = _relImage(NoteMd.write(_editor.document));
    final title = _title.text.trim();
    if (_id.isEmpty && title.isEmpty && body.trim().isEmpty) return;

    _saving = true;
    _retry?.cancel();
    _retry = null;

    await NoteLocal.saveDraft(draftKey, title: title, body: body, rev: _rev);
    if (!mounted) {
      _saving = false;
      return;
    }
    setState(() => _state = '已存本机');

    String? err;
    try {
      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final r = await http
          .post(
            Uri.parse('${kBaseUrl}api/note/save'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'id': _id,
              'title': title,
              'body': body,
              'date': _date.isEmpty
                  ? '${now.year}-${two(now.month)}-${two(now.day)}'
                  : _date,
              'time': _time.isEmpty
                  ? '${two(now.hour)}:${two(now.minute)}'
                  : _time,
              'base_rev': _rev,
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw Exception('服务回了 ${r.statusCode}');
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      final note = (d is Map ? d['note'] : null);
      if (note is Map) {
        _id = '${note['id'] ?? _id}';
        _rev = (note['rev'] as num?)?.toInt();
        _date = '${note['date'] ?? _date}';
        _time = '${note['time'] ?? _time}';
      }
    } catch (e) {
      err = '$e';
    }

    if (!mounted) {
      _saving = false;
      return;
    }
    final ok = err == null;
    setState(() {
      _saving = false;
      _synced = ok;
      if (ok) {
        _dirty = false;
        _retryCount = 0;
        _error = null;
        _state = '已保存';
      } else {
        // 这一版已经在本机底稿里了，别拿「还没存」吓人。
        _error = auto ? null : err;
        _state = '没存上，草稿在本机';
      }
    });

    if (ok) {
      await NoteLocal.clearDraft(draftKey);
    } else {
      _scheduleRetry();
    }

    if (_pending && mounted) {
      _pending = false;
      unawaited(_save(auto: true));
    }
  }

  /// 网络没通也别把这一版晾着：5s / 20s / 60s 各再试一次；之后照常改字会重新开始。
  void _scheduleRetry() {
    if (_retryCount >= 3) return;
    const waits = [5, 20, 60];
    final wait = waits[_retryCount.clamp(0, waits.length - 1)];
    _retryCount++;
    _retry?.cancel();
    _retry = Timer(Duration(seconds: wait), () {
      if (!mounted || _saving) return;
      unawaited(_save(auto: true));
    });
  }

  /// 回去的时候不等网络：`_save` 先把这一版写进本机底稿（几毫秒），
  /// 上传在后台跑完。之前这里 await 整趟，网络慢的时候按返回要等一下才动。
  Future<void> _onLeave() async {
    if (!_dirty && _synced) return;
    if (_saving) {
      _pending = true;
      return;
    }
    unawaited(_save());
  }

  String get _dateLine {
    if (_date.isEmpty) {
      final now = DateTime.now();
      return '${now.year} 年 ${now.month} 月 ${now.day} 日';
    }
    final p = _date.split('-');
    if (p.length < 3) return _date;
    return '${p[0]} 年 ${int.tryParse(p[1]) ?? 0} 月 ${int.tryParse(p[2]) ?? 0} 日';
  }

  @override
  Widget build(BuildContext context) {
    final skin = HomeSkin.of(context);
    final n = NoteInk.of(skin.isDark);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _onLeave();
        if (mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: n.bg,
        body: SafeArea(
          child: Column(
            children: [
              _topBar(n),
              if (_error != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  color: const Color(0x22B4523F),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFB4523F),
                    ),
                  ),
                ),
              Expanded(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                  decoration: BoxDecoration(
                    color: n.paper,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(6),
                      bottom: Radius.circular(14),
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x09515040),
                        blurRadius: 14,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.only(bottom: 5),
                                decoration: BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(color: n.rule),
                                  ),
                                ),
                                child: Text(
                                  _dateLine,
                                  style: TextStyle(
                                    fontSize: 11,
                                    height: 1.6,
                                    color: n.muted,
                                    fontFamily: 'Georgia',
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Text(
                                _time,
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.6,
                                  color: n.muted,
                                  fontFamily: 'Georgia',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: TextField(
                          controller: _title,
                          onChanged: (_) => _markDirty(),
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 18,
                            height: 1.4,
                            fontWeight: FontWeight.w600,
                            color: n.ink,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: '标题（可以不写）',
                            hintStyle: TextStyle(
                              fontSize: 16,
                              color: n.muted.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        // 手机上 appflowy 只画选中手柄和放大镜，不带系统那排「复制」；
                        // 包一层补一条浮条，选中字就能复制。
                        child: MobileFloatingToolbar(
                          editorState: _editor,
                          editorScrollController: _scroll,
                          floatingToolbarHeight: _SelectionBar.height,
                          toolbarBuilder: _buildSelectionBar,
                          child: AppFlowyEditor(
                            editorState: _editor,
                            editorScrollController: _scroll,
                            blockComponentBuilders: _builders,
                            editorStyle: _style(skin.isDark, n),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 10, 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Opacity(
                              opacity: 0.85,
                              child: Image.asset(
                                'assets/art/note.png',
                                height: 40,
                                filterQuality: FilterQuality.medium,
                              ),
                            ),
                            const Spacer(),
                            _toolbar(n),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 标准块渲染器全留着，只把空段落的提示换掉。
  /// 之前用 for + if/else 生成了残缺的 map，图片/列表那几块找不到渲染器，
  /// 库就退化成一句英文「placeholder」。
  Map<String, BlockComponentBuilder> _makeBuilders() => {
    ...standardBlockComponentBuilderMap,
    ParagraphBlockKeys.type: ParagraphBlockComponentBuilder(
      configuration: standardBlockComponentConfiguration.copyWith(
        placeholderText: (_) => '把今天的小事写下来…',
      ),
    ),
    ImageBlockKeys.type: _ImageMenuBuilder(onTap: _openImageSheet),
  };

  /// 浅色/深色各缓存一份：样式对象每次新建，appflowy 会把整棵树当成新配置。
  EditorStyle _style(bool dark, NoteInk n) {
    final cached = dark ? _styleDark : _styleLight;
    if (cached != null) return cached;
    final s = EditorStyle.mobile(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      cursorColor: n.accent,
      selectionColor: n.accent.withValues(alpha: 0.22),
      textStyleConfiguration: TextStyleConfiguration(
        text: TextStyle(fontSize: 15, height: 1.9, color: n.ink),
        bold: TextStyle(fontWeight: FontWeight.w700, color: n.ink),
        italic: TextStyle(fontStyle: FontStyle.italic, color: n.ink),
        underline: TextStyle(
          decoration: TextDecoration.underline,
          color: n.ink,
        ),
        strikethrough: TextStyle(
          decoration: TextDecoration.lineThrough,
          color: n.ink,
        ),
        code: TextStyle(
          backgroundColor: n.rule.withValues(alpha: 0.35),
          color: n.ink,
        ),
      ),
    );
    if (dark) {
      _styleDark = s;
    } else {
      _styleLight = s;
    }
    return s;
  }

  /// 选中文字后浮出来的那条：复制 / 剪切 / 粘贴 / 全选。
  Widget _buildSelectionBar(
    BuildContext context,
    Offset anchor,
    VoidCallback close,
  ) {
    final n = NoteInk.of(HomeSkin.of(context).isDark);
    final selection = _editor.selection;
    final collapsed = selection == null || selection.isCollapsed;
    final rects = _editor.selectionRects();
    return _SelectionBar(
      anchor: anchor,
      selectionBottom: rects.isEmpty ? anchor.dy : rects.last.bottom,
      ink: n,
      hasSelection: !collapsed,
      onCopy: () {
        handleCopy(_editor);
        close();
        _toast('已复制');
      },
      onCut: () {
        if (collapsed) return;
        handleCut(_editor);
        close();
        _toast('已剪切');
      },
      onPaste: () {
        close();
        handlePaste(_editor);
      },
      onSelectAll: () {
        final last = _editor.getLastSelectable();
        if (last == null) return;
        _editor.updateSelectionWithReason(
          Selection(
            start: Position(path: [0]),
            end: last.$2.end(last.$1),
          ),
          reason: SelectionUpdateReason.selectAll,
        );
      },
    );
  }

  Widget _toolbar(NoteInk n) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _tool(n, Icons.image_outlined, '插图', _pickImage),
        _tool(
          n,
          Icons.format_list_bulleted,
          '无序',
          () => insertBulletedListAfterSelection(_editor),
        ),
        _tool(
          n,
          Icons.format_list_numbered,
          '编号',
          () => insertNumberedListAfterSelection(_editor),
        ),
        _tool(
          n,
          Icons.check_box_outlined,
          '待办',
          () => insertCheckboxAfterSelection(_editor),
        ),
      ],
    );
  }

  Widget _tool(NoteInk n, IconData icon, String tip, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        margin: const EdgeInsets.only(left: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: n.rule),
        ),
        child: Icon(icon, size: 17, color: n.muted),
      ),
    );
  }

  /// 插图：选一张 → 传服务端 → 在光标后插一个图片块（360 宽，不顶满纸）。
  Future<void> _pickImage() async {
    final picked = await _pickImageBytes();
    if (picked == null) return;
    final up = await _uploadImage(picked.$1, picked.$2);
    if (up == null) {
      if (mounted) setState(() => _state = '没存上');
      return;
    }
    final ratio = up.ratio;
    final ok = insertNodeAfterSelection(
      _editor,
      imageNode(
        url: up.url,
        align: 'center',
        width: 240,
        height: ratio == null ? null : 240 * ratio,
      ),
    );
    if (ok) {
      // 图下面接一个空段落，把光标放进去：插完就能接着写，
      // 不然光标会停在图片块上（那里没有可编辑的内容，按退格也删不掉图）。
      insertNodeAfterSelection(_editor, paragraphNode());
    }
    await _save();
  }

  /// 打开系统选图面板，只管拿字节回来；取消或读不出来就返回 null。
  Future<(Uint8List, String)?> _pickImageBytes() async {
    FilePickerResult? res;
    try {
      res = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
    } catch (e) {
      _toast('打不开选图面板：$e');
      return null;
    }
    if (res == null || res.files.isEmpty) return null;
    final f = res.files.first;
    final bytes = f.bytes;
    if (bytes == null) {
      _toast('这张图读不出来');
      return null;
    }
    return (bytes, (f.extension ?? 'jpg').toLowerCase());
  }

  /// 把图传到服务器，拿回文档里该写的绝对地址；顺带量高宽比、记到本机。
  Future<({String url, double? ratio})?> _uploadImage(
    Uint8List bytes,
    String ext,
  ) async {
    final mime = ext == 'png'
        ? 'image/png'
        : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
    setState(() => _state = '传图…');
    try {
      final r = await http
          .post(
            Uri.parse('${kBaseUrl}api/note/image'),
            headers: {'Content-Type': mime},
            body: bytes,
          )
          .timeout(const Duration(seconds: 90));
      final d = jsonDecode(utf8.decode(r.bodyBytes));
      if (r.statusCode != 200 || d is! Map || d['url'] is! String) {
        throw Exception('${d is Map ? d['error'] : '服务回了 ${r.statusCode}'}');
      }
      final rel = d['url'] as String;
      final abs = '$kBaseUrl${rel.startsWith('/') ? rel.substring(1) : rel}';
      // 插图这一刻就知道它多高：写进 node 再记一份到本机，
      // 免得图片块先占 0 高、解码完再撑开把下面的字顶下去。
      final ratio = await _ratioOfBytes(bytes);
      if (ratio != null) NoteLocal.putRatio(abs, ratio);
      return (url: abs, ratio: ratio);
    } catch (e) {
      _toast('没传上：$e');
      return null;
    }
  }

  /// 这张图的高宽比（h/w）；量不出来就返回 null，图片块就照没有高度走。
  Future<double?> _ratioOfBytes(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 480);
      final img = (await codec.getNextFrame()).image;
      final r = img.width == 0 ? null : img.height / img.width;
      img.dispose();
      return (r != null && r.isFinite && r > 0) ? r : null;
    } catch (_) {
      return null;
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(fontSize: 13)),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Widget _topBar(NoteInk n) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: n.bg,
        border: Border(
          bottom: BorderSide(color: n.rule.withValues(alpha: 0.6)),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.arrow_back, size: 20, color: n.ink),
            onPressed: () async {
              await _onLeave();
              if (mounted) Navigator.of(context).pop();
            },
          ),
          Text(
            '便笺',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: n.ink,
            ),
          ),
          const Spacer(),
          // 转圈只代表「网络那半程还在跑」；本机这版已经落了，文案一直留着。
          if (_saving)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: SizedBox(
                width: 10,
                height: 10,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: n.accent,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: Text(
              _state,
              style: TextStyle(fontSize: 11.5, color: n.muted),
            ),
          ),
          IconButton(
            icon: Icon(Icons.done_all, size: 20, color: n.accent),
            onPressed: () => _save(),
          ),
        ],
      ),
    );
  }

  // ── 图片块的操作入口 ───────────────────────────────────────────
  // appflowy 的图片块只支持「把光标放到块上按退格」，触屏上既看不见块选中了
  // 没有，又常常把退格打到正文里。这里点一下图就弹一张操作单。

  Future<void> _openImageSheet(Node node) async {
    final n = NoteInk.of(HomeSkin.of(context).isDark);
    final url = node.attributes[ImageBlockKeys.url] as String? ?? '';
    final cur =
        (node.attributes[ImageBlockKeys.width] as num?)?.toDouble() ?? 240;
    final full = MediaQuery.of(context).size.width - 32;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: n.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: n.rule,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 10),
            _imgSheetRow(
              c,
              n,
              Icons.photo_size_select_small,
              '小一点',
              'w:160',
              cur: cur,
              target: 160,
            ),
            _imgSheetRow(
              c,
              n,
              Icons.photo_size_select_large,
              '中间大小',
              'w:240',
              cur: cur,
              target: 240,
            ),
            _imgSheetRow(
              c,
              n,
              Icons.photo_size_select_actual,
              '铺满一行',
              'w:full',
              cur: cur,
              target: full,
            ),
            _imgSheetRow(c, n, Icons.swap_horiz, '换一张图', 'replace'),
            _imgSheetRow(
              c,
              n,
              Icons.delete_outline,
              '删除这张图',
              'del',
              danger: true,
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'del') {
      _deleteImageBlock(node);
      return;
    }
    if (choice == 'replace') {
      await _replaceImage(node);
      return;
    }
    final w = choice == 'w:full' ? full : double.parse(choice.substring(2));
    final r = NoteLocal.ratioOf(url) ?? await _measureRatio(url);
    node.updateAttributes({
      ImageBlockKeys.width: w,
      if (r != null) ImageBlockKeys.height: w * r,
    });
    _markDirty();
  }

  Widget _imgSheetRow(
    BuildContext c,
    NoteInk n,
    IconData icon,
    String label,
    String value, {
    double? cur,
    double? target,
    bool danger = false,
  }) {
    final on = cur != null && target != null && (cur - target).abs() < 6;
    final color = danger ? const Color(0xFFB4432F) : n.ink;
    return InkWell(
      onTap: () => Navigator.of(c).pop(value),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(width: 14),
            Text(label, style: TextStyle(fontSize: 15, color: color)),
            const Spacer(),
            if (on) Icon(Icons.check, size: 18, color: n.accent),
          ],
        ),
      ),
    );
  }

  void _deleteImageBlock(Node node) {
    final count = _editor.document.root.children.length;
    final i = node.path.isNotEmpty ? node.path.last : 0;
    final tx = _editor.transaction;
    if (count <= 1) {
      // 整篇只剩这张图：先补一个空段落，别让文档变成空树。
      tx.insertNode([i + 1], paragraphNode());
    }
    tx.deleteNode(node);
    tx.afterSelection = Selection.collapsed(Position(path: [i], offset: 0));
    _editor.apply(tx);
    _markDirty();
  }

  Future<void> _replaceImage(Node node) async {
    final picked = await _pickImageBytes();
    if (picked == null) return;
    final up = await _uploadImage(picked.$1, picked.$2);
    if (up == null) return;
    final w =
        (node.attributes[ImageBlockKeys.width] as num?)?.toDouble() ?? 240;
    node.updateAttributes({
      ImageBlockKeys.url: up.url,
      if (up.ratio != null) ImageBlockKeys.height: w * up.ratio!,
    });
    _markDirty();
    _toast('换好了');
  }
}

/// 点一下图片弹出操作单：删除 / 换一张 / 宽度。
class _ImageMenuBuilder extends ImageBlockComponentBuilder {
  _ImageMenuBuilder({required this.onTap});

  final void Function(Node node) onTap;

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return _ImageWithMenu(
      key: node.key,
      node: node,
      onTap: () => onTap(node),
      showActions: showActions(node),
      configuration: configuration,
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
      actionTrailingBuilder: (context, state) =>
          actionTrailingBuilder(blockComponentContext, state),
    );
  }
}

class _ImageWithMenu extends ImageBlockComponentWidget {
  const _ImageWithMenu({
    super.key,
    required super.node,
    required this.onTap,
    super.showActions,
    super.actionBuilder,
    super.actionTrailingBuilder,
    super.configuration = const BlockComponentConfiguration(),
  });

  final VoidCallback onTap;

  @override
  State<ImageBlockComponentWidget> createState() => _ImageWithMenuState();
}

class _ImageWithMenuState extends ImageBlockComponentWidgetState {
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: (widget as _ImageWithMenu).onTap,
      child: super.build(context),
    );
  }
}

/// 选区浮条：把 appflowy 在手机上缺的那一步「复制」补上。
///
/// 位置按选区顶端算；贴到屏幕顶就翻到选区下面，左右夹在屏幕里。
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.anchor,
    required this.selectionBottom,
    required this.ink,
    required this.hasSelection,
    required this.onCopy,
    required this.onCut,
    required this.onPaste,
    required this.onSelectAll,
  });

  static const double height = 44;
  static const double _width = 216;
  static const double _gap = 8;

  final Offset anchor;
  final double selectionBottom;
  final NoteInk ink;
  final bool hasSelection;
  final VoidCallback onCopy;
  final VoidCallback onCut;
  final VoidCallback onPaste;
  final VoidCallback onSelectAll;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final minTop = media.padding.top + 6;
    var top = anchor.dy - height - _gap;
    if (top < minTop) top = selectionBottom + _gap;
    final maxLeft = media.size.width - _width - 8;
    final left = (anchor.dx - _width / 2).clamp(
      8.0,
      maxLeft < 8 ? 8.0 : maxLeft,
    );

    return Positioned(
      left: left,
      top: top,
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: _width,
          height: height,
          decoration: BoxDecoration(
            color: ink.ink,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              _item('复制', onCopy),
              _divider(),
              _item('剪切', onCut, enabled: hasSelection),
              _divider(),
              _item('粘贴', onPaste),
              _divider(),
              _item('全选', onSelectAll),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(String label, VoidCallback onTap, {bool enabled = true}) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                onTap();
              }
            : null,
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              height: 1,
              color: ink.bg.withValues(alpha: enabled ? 1 : 0.4),
            ),
          ),
        ),
      ),
    );
  }

  Widget _divider() =>
      Container(width: 1, height: 16, color: ink.bg.withValues(alpha: 0.16));
}
