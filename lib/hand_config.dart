import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 「连哪台电脑」的运行时配置。
///
/// 打包装机时地址和口令是编译期 --dart-define 进去的（见 build.sh），
/// 换手机、换电脑、换网段都得重打包，所以她一直没法自己换。
/// 这里把两者搬到 App 私有目录的 hand_config.json：配对一次，之后 App
/// 一直用这份；没配对过就退回编译期那份，行为不变。
///
/// 口令是后端（Hermes）发的设备 token，服务端只存 sha256，撤销在面板设置里。
class HandConfig {
  static String base = '';
  static String token = '';
  static String name = '';

  static bool get paired => token.isNotEmpty && base.isNotEmpty;

  static File? _file;

  static Future<File> _configFile() async {
    final cached = _file;
    if (cached != null) return cached;
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final file = File('${dir.path}/hand_config.json');
    _file = file;
    return file;
  }

  static Future<void> load() async {
    try {
      final file = await _configFile();
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      final data = jsonDecode(raw);
      if (data is! Map) return;
      base = normalizeBase(data['base'] as String?);
      token = (data['token'] as String? ?? '').trim();
      name = (data['name'] as String? ?? '').trim();
    } catch (_) {
      // 文件坏了就当没配对过，别挡开机。
    }
  }

  static Future<void> save({
    String? baseIn,
    String? tokenIn,
    String? nameIn,
  }) async {
    if (baseIn != null) base = normalizeBase(baseIn);
    if (tokenIn != null) token = tokenIn.trim();
    if (nameIn != null) name = nameIn.trim();
    try {
      final file = await _configFile();
      await file.writeAsString(jsonEncode({
        'base': base,
        'token': token,
        'name': name,
      }));
    } catch (_) {
      // 写不进去就先只在内存里生效，这次运行能用；下次冷启动回退编译期配置。
    }
  }

  static Future<void> clear() async {
    base = '';
    token = '';
    name = '';
    try {
      final file = await _configFile();
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// 手输地址容错：没写 scheme 按 http 补，末尾补 /（build.sh 也是这么要求的）。
  static String normalizeBase(String? raw) {
    var value = (raw ?? '').trim();
    if (value.isEmpty) return '';
    if (!value.contains('://')) value = 'http://$value';
    if (!value.endsWith('/')) value = '$value/';
    return value;
  }
}
