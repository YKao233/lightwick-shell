// 平滑出字的速度表：小回复要像打字，大回复别拖太久。
import 'package:flutter_test/flutter_test.dart';
import 'package:lightwick_shell/agent/stream_reveal.dart';

/// 从 [backlog] 开始，每拍取一次，返回总拍数。
int _ticksFor(SmoothReveal r, int backlog) {
  var left = backlog;
  var ticks = 0;
  while (left > 0) {
    final pick = r.nextPick(left);
    expect(pick, greaterThan(0));
    expect(pick, lessThanOrEqualTo(backlog));
    left -= pick;
    ticks++;
    expect(ticks, lessThan(10000), reason: '取不完');
  }
  return ticks;
}

void main() {
  test('一句短回复大概一秒半才露完，不是一帧铺满', () {
    final ticks = _ticksFor(SmoothReveal(), 60);
    // 50ms 一拍：30 拍 = 1.5s。
    expect(ticks, greaterThanOrEqualTo(25));
    expect(ticks, lessThanOrEqualTo(35));
  });

  test('第一次只放两个字的节奏', () {
    final r = SmoothReveal();
    expect(r.nextPick(60), 2);
    expect(r.nextPick(2), 2);
  });

  test('长回复会加速，但一拍不超过四十个字', () {
    final r = SmoothReveal();
    var left = 1500;
    var maxPick = 0;
    while (left > 0) {
      final pick = r.nextPick(left);
      maxPick = pick > maxPick ? pick : maxPick;
      left -= pick;
    }
    expect(maxPick, lessThanOrEqualTo(40));
    // 五秒左右追上：既别让读者等太久，也别一屏全出。
    final ticks = _ticksFor(SmoothReveal(), 1500);
    expect(ticks, greaterThan(80));
    expect(ticks, lessThan(170));
  });

  test('欠字归零时不吐出多余的', () {
    expect(SmoothReveal().nextPick(0), 0);
    expect(SmoothReveal().nextPick(-3), 0);
  });
}
