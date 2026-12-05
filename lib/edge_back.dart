import 'package:flutter/material.dart';

/// 屏幕两边的「拖一下返回」。
///
/// 为什么要有这个东西：壳里不少页面自带顶栏（`<html data-shell-chrome="none">`），
/// 那种页面壳不画自己的返回条，返回本该交给系统手势。可系统手势在部分机型上
/// 会被 WebView 里的横向滚动吃掉——用户从最右边往左滑，什么都没发生。
/// 所以自己补一条：从左右边缘往内拖够 56dp 就算返回。
///
/// 只挂在网页页上（ViewerPage / WebTab）。首页卡片墙本来就是横着翻页的，
/// 挂上去会把「翻下一张」抢掉。
class EdgeBackCatcher extends StatefulWidget {
  const EdgeBackCatcher({
    super.key,
    required this.child,
    required this.onBack,
    this.width = 26,
  });

  final Widget child;

  /// 拖够了以后干什么：通常是「先退网页，退不动再退出这一页」。
  final VoidCallback onBack;

  /// 两侧的热区宽度。太宽会挡页面边缘的按钮，太窄不好摸。
  final double width;

  @override
  State<EdgeBackCatcher> createState() => _EdgeBackCatcherState();
}

class _EdgeBackCatcherState extends State<EdgeBackCatcher> {
  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          width: widget.width,
          child: _DragZone(
            // 右边缘：往左拖（dx 为负）算返回
            fired: (dx) => dx < -56,
            onBack: widget.onBack,
          ),
        ),
        Positioned(
          top: 0,
          bottom: 0,
          left: 0,
          width: widget.width,
          child: _DragZone(fired: (dx) => dx > 56, onBack: widget.onBack),
        ),
      ],
    );
  }
}

class _DragZone extends StatefulWidget {
  const _DragZone({required this.fired, required this.onBack});

  /// 松手时判定：累计位移到什么程度算「拖够了」。
  final bool Function(double dx) fired;
  final VoidCallback onBack;

  @override
  State<_DragZone> createState() => _DragZoneState();
}

class _DragZoneState extends State<_DragZone> {
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // translucent：这一条不该把边缘的点击全吞掉，只是顺便收一下拖拽。
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _dx = 0,
      onHorizontalDragUpdate: (d) => _dx += d.delta.dx,
      onHorizontalDragEnd: (_) {
        final dx = _dx;
        _dx = 0;
        if (widget.fired(dx)) widget.onBack();
      },
      onHorizontalDragCancel: () => _dx = 0,
    );
  }
}
