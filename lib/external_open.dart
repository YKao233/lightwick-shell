import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

/// 把收藏夹里的 office 文件交给系统里能打开它的应用（WPS、Office、各种查看器）。
///
/// 为什么不直接在壳里渲染：Flutter 生态里没有免费的、docx/xlsx/pptx 通吃的渲染组件，
/// 自己解析一遍排版全走样，接商业 SDK 又要按年付费。这类文件用户本来就有 WPS，
/// 交给它比我们自己画一遍强。
///
/// 为什么先下到应用私有目录：下载地址是 http 链接，外部应用拿到链接打不开；
/// Android 7 之后也不允许把 file:// 直接递给别的应用（FileUriExposedException）。
/// open_filex 会用 FileProvider 把应用 cache 里的文件借出去，那边读到的是一张临时许可。
class ExternalOpenResult {
  final bool ok;

  /// 失败时给用户看的一句话；成功时是空串。
  final String message;

  const ExternalOpenResult(this.ok, this.message);

  static const opened = ExternalOpenResult(true, '');
}

/// 需要交给外部应用的扩展名。其余类型壳里自己能看（md 有阅读页，pdf 有 pdf_page，
/// 图片和视频 WebView 也认）。
const kExternalOpenExts = <String>{
  'doc',
  'docx',
  'xls',
  'xlsx',
  'ppt',
  'pptx',
  'odt',
  'ods',
  'odp',
  'rtf',
};

bool wantsExternalOpen(String ext) =>
    kExternalOpenExts.contains(ext.toLowerCase().replaceAll('.', ''));

Future<ExternalOpenResult> openWithExternalApp({
  required String url,
  required String fileName,
  Map<String, String> headers = const <String, String>{},
}) async {
  final File file;
  try {
    file = await _fetchToCache(url, fileName, headers);
  } catch (e) {
    return ExternalOpenResult(false, '没取到文件：${_plain(e)}');
  }

  final result = await OpenFilex.open(file.path, type: _mime(fileName));
  switch (result.type) {
    case ResultType.done:
      return ExternalOpenResult.opened;
    case ResultType.noAppToOpen:
      return ExternalOpenResult(
        false,
        '手机上还没有能打开 .${_ext(fileName)} 的应用，装个 WPS 就行',
      );
    case ResultType.fileNotFound:
      return const ExternalOpenResult(false, '文件没落到手机上，再试一次');
    case ResultType.permissionDenied:
      return const ExternalOpenResult(false, '系统没给它读这个文件的权限');
    case ResultType.error:
      return ExternalOpenResult(
        false,
        result.message.trim().isEmpty ? '系统打不开这个文件' : result.message,
      );
  }
}

/// 下到临时目录，返回落地后的文件。
Future<File> _fetchToCache(
  String url,
  String name,
  Map<String, String> headers,
) async {
  final dir = await getTemporaryDirectory();
  // 收藏夹里的名字可能带斜杠以外的怪字符，统统压平，别让它写到目录外
  final safe = name.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
  final file = File('${dir.path}/$safe');

  final client = http.Client();
  try {
    final req = http.Request('GET', Uri.parse(url));
    req.headers.addAll(headers);
    final res = await client.send(req).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw '服务器说 ${res.statusCode}';
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in res.stream) {
      builder.add(chunk);
    }
    final bytes = builder.takeBytes();
    if (bytes.isEmpty) throw '取回来是空的';
    await file.writeAsBytes(bytes, flush: true);
  } finally {
    client.close();
  }
  return file;
}

String _ext(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 ? '' : name.substring(i + 1).toLowerCase();
}

/// 传对 MIME 比让插件按后缀猜可靠——有些文件是 `.doc` 但其实存成了新版格式。
String? _mime(String name) {
  switch (_ext(name)) {
    case 'doc':
      return 'application/msword';
    case 'docx':
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    case 'xls':
      return 'application/vnd.ms-excel';
    case 'xlsx':
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    case 'ppt':
      return 'application/vnd.ms-powerpoint';
    case 'pptx':
      return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
    case 'odt':
      return 'application/vnd.oasis.opendocument.text';
    case 'ods':
      return 'application/vnd.oasis.opendocument.spreadsheet';
    case 'odp':
      return 'application/vnd.oasis.opendocument.presentation';
    case 'rtf':
      return 'application/rtf';
    default:
      return null;
  }
}

String _plain(Object e) =>
    e.toString().replaceFirst(RegExp(r'^(Exception|FormatException):\s*'), '');
