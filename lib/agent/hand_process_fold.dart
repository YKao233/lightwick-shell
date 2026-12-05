import 'package:flutter/material.dart';

import 'agent_material.dart';
import '../theme.dart';

/// 工具调用的一小步：正在跑 / 跑完了 / 出错。
class ProcessStep {
  ProcessStep(this.label);

  final String label;
  bool done = false;
  bool bad = false;
}

/// 过程默认折起来：一行「看过几步」，点开才一小条一小条地看。
class HandProcessFold extends StatefulWidget {
  const HandProcessFold({
    super.key,
    required this.steps,
    required this.busy,
    required this.skin,
    required this.tokens,
  });

  final List<ProcessStep> steps;
  final bool busy;
  final SottoSkin skin;
  final Tokens tokens;

  @override
  State<HandProcessFold> createState() => _HandProcessFoldState();
}

class _HandProcessFoldState extends State<HandProcessFold> {
  /// null = 跟着忙不忙走；用户点过之后就按用户的。
  bool? _open;

  bool get _expanded => _open ?? widget.busy;

  @override
  Widget build(BuildContext context) {
    final s = widget.skin;
    final t = widget.tokens;
    final n = widget.steps.length;
    final summary = widget.busy
        ? (n == 0 ? '在看…' : widget.steps.last.label)
        : (n == 1 ? widget.steps.first.label : '看过 $n 步');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _open = !_expanded),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 26),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedRotation(
                  turns: _expanded ? 0.25 : 0,
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 15,
                    color: s.muted,
                  ),
                ),
                const SizedBox(width: 3),
                Flexible(
                  child: Text(
                    summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: sansStyle(t, size: SottoSkin.smallSize, color: s.muted),
                  ),
                ),
                if (widget.busy) ...[
                  const SizedBox(width: 7),
                  SizedBox.square(
                    dimension: 10,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.4,
                      color: s.heart,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.only(top: 5, left: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final step in widget.steps)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (step.done)
                          Icon(
                            step.bad ? Icons.error_outline : Icons.check,
                            size: 12,
                            color: s.pink,
                          )
                        else
                          SizedBox.square(
                            dimension: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.4,
                              color: s.heart,
                            ),
                          ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            step.label,
                            style: sansStyle(
                              t,
                              size: SottoSkin.smallSize,
                              color: s.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
