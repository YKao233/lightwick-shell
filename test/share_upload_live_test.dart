import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/share_bridge.dart';

/// 对着真实手帐服务跑一遍「流式传文件进收藏夹」——v0.14.4 就是这条路上
/// 解析返回体时抛 invalid characters（上传其实已成功）。默认跳过，
/// 要跑：flutter test test/share_upload_live_test.dart --dart-define=HAND_BASE=http://127.0.0.1:8765/
void main() {
  const base = String.fromEnvironment('HAND_BASE');

  test('真实服务：中文路径的返回体能解析，文件落进收藏夹', () async {
    final tmp = File('${Directory.systemTemp.path}/分享接收自测-20261127.txt')
      ..writeAsStringSync('hello 小花手帐\n' * 200);
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync();
    });

    final payload = await ShareSaver.uploadFileToVault(
      tmp,
      name: '分享接收自测-20261127.txt',
    );

    expect(payload['ok'], true);
    expect(payload['size'], tmp.lengthSync());
    expect(payload['path'], contains('收藏夹'));
    expect(payload['name'], contains('分享接收自测'));

    // 删掉刚才传上去的那份，别留在她的收藏夹里
    final saved = File(payload['path'] as String);
    expect(saved.existsSync(), true);
    saved.deleteSync();
  }, skip: base.isEmpty ? '需要 --dart-define=HAND_BASE=…' : false);
}
