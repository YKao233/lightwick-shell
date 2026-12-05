import 'package:flutter/material.dart';

/// 确认弹层里的「我要动的东西」预览。
///
/// run_script 的确认条要把整段代码露给她看，参数一长就会把弹层撑出屏幕
/// （0.35.x 之前的 overflow）。这里统一定一个高度上限，内容在里面滚，
/// 按钮永远留在屏幕里。
class AskPreview extends StatelessWidget {
  const AskPreview({
    super.key,
    required this.text,
    required this.style,
    this.maxHeight = 260,
  });

  final String text;
  final TextStyle style;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        primary: false,
        child: Text(text, style: style),
      ),
    );
  }
}
