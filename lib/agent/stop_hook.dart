import 'package:dart_agent_core/dart_agent_core.dart';

/// 一次奔跑的「停」信号。
///
/// 模型一块一块吐字的时候，钩子每次都会问一句「还继续吗」；
/// 她把停止键按下去，这里就变成 true，下一块字直接被拦掉。
class StopSignal {
  bool _stopped = false;

  bool get stopped => _stopped;

  void stop() => _stopped = true;

  void reset() => _stopped = false;
}

/// 把 [StopSignal] 接到 agent 的流上。
///
/// 用 [ModelChunkHookResult.abort]：这一跑会以「被钩子叫停」结束，
/// 已经不是她的错，页面那边认这个信号、不当成出错。
class StopHook extends AgentHook {
  StopHook(this.signal);

  final StopSignal signal;

  @override
  Future<ModelChunkHookResult> onModelChunk(
    ModelChunkHookContext context,
  ) async {
    if (signal.stopped) {
      return const ModelChunkHookResult.abort(reason: '她按了停止');
    }
    return const ModelChunkHookResult.proceed();
  }
}
