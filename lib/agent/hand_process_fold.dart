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
///
/// 样子照 Kelivo 的「深度思考」面板：一块很浅的底、圆角、标题行带图标和
/// 箭头，展开后每一步前面有对应的小图标，最后一步跑着时换成转圈。
class HandProcessFold extends StatefulWidget {
  const HandProcessFold({
    super.key,
    required this.steps,
    required this.busy,
    required this.skin,
    required this.tokens,
    this.defaultOpen = false,
  });

  final List<ProcessStep> steps;
  final bool busy;
  final ConduitSkin skin;
  final Tokens tokens;

  /// 用户把「过程」快捷开关打开时，历史消息里的过程也默认摊开。
  final bool defaultOpen;

  @override
  State<HandProcessFold> createState() => _HandProcessFoldState();
}

class _HandProcessFoldState extends State<HandProcessFold> {
  /// null = 跟着忙不忙 / 全局开关走；用户点过之后就按用户的。
  bool? _open;

  bool get _expanded => _open ?? (widget.busy || widget.defaultOpen);

  IconData _iconFor(ProcessStep step) {
    if (step.bad) return Icons.error_outline_rounded;
    final label = step.label;
    if (label.contains('搜网') || label.contains('搜网上')) {
      return Icons.language_rounded;
    }
    if (label.contains('搜')) return Icons.search_rounded;
    if (label.contains('股票') ||
        label.contains('持仓') ||
        label.contains('查')) {
      return Icons.query_stats_rounded;
    }
    if (label.contains('便笺') ||
        label.contains('笔记') ||
        label.contains('记')) {
      return Icons.sticky_note_2_outlined;
    }
    if (label.contains('网页') || label.contains('网址')) {
      return Icons.link_rounded;
    }
    if (label.contains('报告')) return Icons.description_outlined;
    if (label.contains('文件') || label.contains('看')) {
      return Icons.folder_open_rounded;
    }
    if (label.contains('待办')) return Icons.checklist_rounded;
    if (label.contains('脚本') || label.contains('终端')) {
      return Icons.terminal_rounded;
    }
    return Icons.bolt_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.skin;
    final t = widget.tokens;
    final n = widget.steps.length;
    final summary = widget.busy
        ? (n == 0 ? '在看…' : widget.steps.last.label)
        : (n == 1 ? widget.steps.first.label : '看过 $n 步');
    return Container(
      decoration: BoxDecoration(
        color: s.quote.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: s.line.withValues(alpha: .75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _open = !_expanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 14,
                    color: s.muted,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sansStyle(
                        t,
                        size: ConduitSkin.smallSize,
                        weight: FontWeight.w500,
                        color: s.ink.withValues(alpha: .72),
                      ),
                    ),
                  ),
                  if (widget.busy) ...[
                    const SizedBox(width: 6),
                    SizedBox.square(
                      dimension: 10,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.4,
                        color: s.heart,
                      ),
                    ),
                  ],
                  const SizedBox(width: 3),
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
                ],
              ),
            ),
          ),
          if (_expanded)
            Container(
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 9),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: s.line.withValues(alpha: .7)),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final step in widget.steps)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (step.done)
                            Icon(
                              _iconFor(step),
                              size: 13,
                              color: step.bad ? s.heart : s.muted,
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.only(top: 0.5),
                              child: SizedBox.square(
                                dimension: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.4,
                                  color: s.heart,
                                ),
                              ),
                            ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              step.label,
                              style: sansStyle(
                                t,
                                size: ConduitSkin.smallSize,
                                color: s.muted,
                                height: 1.35,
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
      ),
    );
  }
}
