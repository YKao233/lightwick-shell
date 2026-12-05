import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/stop_hook.dart';

void main() {
  test('停止信号只能开一次、复位后又跑起来', () {
    final s = StopSignal();
    expect(s.stopped, isFalse);
    s.stop();
    expect(s.stopped, isTrue);
    // 再按一次也不会翻回去
    s.stop();
    expect(s.stopped, isTrue);
    s.reset();
    expect(s.stopped, isFalse);
  });
}
