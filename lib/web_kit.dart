import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'api.dart';

/// WebView 那点反复要写的公共活儿，抽出来一处维护。

final String _baseHost = Uri.parse(kBaseUrl).host;

/// 指向站点根（手帐首页本身）的导航。
///
/// 网页里不少页面的「返回」箭头在非 iframe 环境下是 `location.assign('/')`，
/// 也就是打开手帐首页。壳里如果让它加载，就变成「手帐里又套了一个手帐」。
bool isAppRootUrl(String raw) {
  final u = Uri.tryParse(raw);
  if (u == null || !u.hasAuthority) return false;
  if (u.host != _baseHost) return false;
  final p = u.path;
  return p.isEmpty ||
      p == '/' ||
      p == '/index.html' ||
      p == '/__app_ui_v1.html';
}

/// webview 拿到的是裸路径，会直接 Uri.parse；给它 file:// 形式才读得到。
String fileUri(String path) =>
    path.startsWith('file://') ? path : 'file://$path';

/// 网页里的「加图片」「加文件」都是 <input type=file>。
/// 不接这个回调，点了就一点反应也没有——原生壳里也是这么处理的。
///
/// 分流：accept 每一项都是 image/ 或 image/* → 相册（image_picker）；
/// 其余（含空 accept、*/*、video/*）→ 系统文件选择器（file_picker）。
Future<void> wireFilePicker(WebViewController web) async {
  final platform = web.platform;
  if (platform is! AndroidWebViewController) return;
  await platform.setOnShowFileSelector((params) async {
    final accept = params.acceptTypes
        .expand((t) => t.split(','))
        .map((t) => t.trim().toLowerCase())
        .where((t) => t.isNotEmpty)
        .toList(growable: false);
    final imageOnly =
        accept.isNotEmpty && accept.every((t) => t.startsWith('image/'));
    if (!imageOnly) {
      // 只取 .ext 形式的项；过滤后一个都没有就退回 FileType.any，不构造空 custom。
      final exts = accept
          .where((t) => t.startsWith('.') && t.length > 1)
          .map((t) => t.substring(1))
          .toSet()
          .toList(growable: false);
      final result = await FilePicker.platform.pickFiles(
        type: exts.isEmpty ? FileType.any : FileType.custom,
        allowedExtensions: exts.isEmpty ? null : exts,
        allowMultiple: params.mode == FileSelectorMode.openMultiple,
      );
      if (result == null) return const <String>[];
      return result.files
          .map((f) => f.path)
          .whereType<String>()
          .map(fileUri)
          .toList(growable: false);
    }
    final picker = ImagePicker();
    if (params.mode == FileSelectorMode.openMultiple) {
      final files = await picker.pickMultiImage(imageQuality: 92);
      return files.map((f) => fileUri(f.path)).toList(growable: false);
    }
    final one = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 92,
    );
    return one == null ? const <String>[] : <String>[fileUri(one.path)];
  });
}

/// 手帐首页里的某个视图（项目 / 收藏 / 体检 / 设置）在网页版是一个 hash 路由：
/// index.html#projects 这样打开就会直接落在那一页。
String appViewUrl(String view) => '${kBaseUrl}index.html?shell=1#$view';
