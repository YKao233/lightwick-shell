/// 把内核推来的整段文字，按「能读」的速度一小片一小片放出来。
///
/// 有的上游一次就把整段话送过来（不是逐字流），照收照画会像刷新一样
/// 啪地铺满一屏；这里按 50ms 一拍、每拍先给两个字，攒得多了再慢慢加速，
/// 读起来和三家里逐字吐字的观感接近。
class SmoothReveal {
  static const int _slow = 2;
  static const int _warm = 120;
  static const int _fast = 600;
  static const int _cap = 40;

  /// 这一拍要放出几个字。[backlog] 是还欠着的字数。
  int nextPick(int backlog) {
    if (backlog <= 0) return 0;
    if (backlog <= _slow) return backlog;
    int pick;
    if (backlog < _warm) {
      pick = _slow;
    } else if (backlog < _fast) {
      pick = _slow + (backlog - _warm) ~/ 30;
    } else {
      pick = 18 + (backlog - _fast) ~/ 50;
    }
    if (pick > _cap) pick = _cap;
    if (pick > backlog) pick = backlog;
    return pick;
  }
}
