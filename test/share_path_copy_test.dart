import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/share_bridge.dart';

/// 分享进收藏夹后自动复制路径（v0.32.0）：剪贴板里放什么、放几条，
/// 剪贴板坏了也不能把「存进收藏夹」算成失败。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('多条路径一行一条，去掉空行和重复', () {
    expect(
      ShareSaver.vaultClipboardText([
        '/home/yao/灯芯/日常/收藏夹/分享-20261204-1.png',
        '',
        '  /home/yao/灯芯/日常/收藏夹/分享-20261204-2.png  ',
        '/home/yao/灯芯/日常/收藏夹/分享-20261204-1.png',
      ]),
      '/home/yao/灯芯/日常/收藏夹/分享-20261204-1.png\n'
      '/home/yao/灯芯/日常/收藏夹/分享-20261204-2.png',
    );
  });

  test('一条路径也没有时是空串，不往剪贴板里塞空行', () {
    expect(ShareSaver.vaultClipboardText(const []), '');
    expect(ShareSaver.vaultClipboardText(const ['', '   ']), '');
  });

  testWidgets('copyVaultPaths 真写进剪贴板，返回条数', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add('${(call.arguments as Map)['text']}');
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    final n = await ShareSaver.copyVaultPaths(const [
      '/home/yao/灯芯/日常/收藏夹/a.png',
      '/home/yao/灯芯/日常/收藏夹/b.png',
    ]);
    expect(n, 2);
    expect(
      copied.single,
      '/home/yao/灯芯/日常/收藏夹/a.png\n/home/yao/灯芯/日常/收藏夹/b.png',
    );
  });

  testWidgets('剪贴板抛错时返回 0，但不会抛到界面上去', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        throw PlatformException(code: 'clipboard-unavailable');
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    final n = await ShareSaver.copyVaultPaths(const [
      '/home/yao/灯芯/日常/收藏夹/a.png',
    ]);
    expect(n, 0);
  });
}
