import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/share_bridge.dart';

void main() {
  test('收藏夹返回体里有中文路径也能解出来（v0.14.4 报 invalid characters 的那个）', () {
    const text = '{"ok": true, "name": "Screenrecorder-2026-11-27-17-47-02-563.mp4", '
        '"size": 9167106, "mtime": 1795774053, "kind": "video", '
        '"path": "/home/yao/灯芯/日常/收藏夹/Screenrecorder-2026-11-27-17-47-02-563.mp4"}';
    final payload = ShareSaver.decodeJsonText(text);
    expect(payload['ok'], true);
    expect(payload['kind'], 'video');
    expect(payload['size'], 9167106);
    expect(payload['path'], contains('收藏夹'));
  });

  test('不是 JSON（比如网关错误页）时返回空 Map，不抛', () {
    expect(ShareSaver.decodeJsonText('<html><body>502</body></html>'), isEmpty);
    expect(ShareSaver.decodeJsonText(''), isEmpty);
  });
}
