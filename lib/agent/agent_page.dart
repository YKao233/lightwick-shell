import 'dart:async';
import 'chat_segments.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_agent_core/dart_agent_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../share_bridge.dart';
import '../theme.dart';
import 'agent_material.dart';
import 'ask_preview.dart';
import 'cards.dart';
import 'cards_view.dart';
import 'core_stream.dart';
import 'stop_hook.dart';
import 'stream_reveal.dart';
import 'history_fit.dart';
import 'inbox_client.dart';
import 'memory_client.dart';
import 'memory_sheet.dart';
import 'models.dart';
import 'profiles.dart';
import 'sessions.dart';
import 'hand_markdown.dart';
import 'hand_process_fold.dart';
import 'loading_dots.dart';

part 'agent_conduit_view.dart';

/// 手帐里的「小助手」。
///
/// 一个 agent、一批模型。顶部那颗药丸选这次用哪家算——GPT 系、Claude、Gemini
/// 都在里面，但不管选哪个，工具都在手机上跑，都能翻便笺、搜报告、记事情，
/// 调了哪一步都看得见。
///
/// 模型清单是服务端给的（`/api/agent/models`），加一家上游不用重打 App。
/// 以前那套「工作 / GPT / Claude」档位已经并进来了，不再分纯聊天。
class AgentPage extends StatefulWidget {
  const AgentPage({
    super.key,
    this.initialPrompt,
    this.initialTitle,
    this.models,
    this.pollInbox = false,
    this.inbox,
  });

  /// 从面板「交给小花」进来时，替她先把这句话发出去。
  final String? initialPrompt;

  /// 会话标题用面板那边的流程名（「过一遍疑问簿」），别截话术首行。
  final String? initialTitle;

  /// 测试或截图时直接给一份模型清单；正常启动还是从 `/api/agent/models` 拉。
  @visibleForTesting
  final List<AgentModel>? models;

  /// 前台每 90 秒去内核收件箱问一次「小花想跟你说一句」。
  ///
  /// 默认关：widget 测试不打开，免得周期定时器留到测试结束；正式入口显式传 true。
  final bool pollInbox;

  /// 测试时塞一个假客户端，不真去连内核。
  @visibleForTesting
  final InboxClient? inbox;

  @override
  State<AgentPage> createState() => _AgentPageState();
}

/// 把一坨网络异常折成一句能看的话。
///
/// 面板递话进来时常常在车上 / 刚换网，DNS 一断就是一屏 DioException，
/// 她看不懂「Failed host lookup」，但看得懂「Tailscale 断了」。
String humanError(Object err) {
  final raw = '$err';
  // 内核自己带回的错（SSE 的 {"err": ...}）：把原因说出来，别让她猜。
  final kernel =
      RegExp(r'模型(?:没回话|没出声)[：:]\s*(.+)$', dotAll: true).firstMatch(raw);
  if (kernel != null) {
    final why = kernel.group(1)!.trim();
    if (RegExp(
      r'timed? ?out|timeout|ECONNRESET|ECONNREFUSED|fetch failed|socket',
      caseSensitive: false,
    ).hasMatch(why)) {
      return '模型那边一时没接上（网络超时）。\n过十几秒再发一次，通常就好。';
    }
    final brief = why.length > 60 ? '${why.substring(0, 60)}…' : why;
    return '模型那边出错了：$brief\n过一会儿再发一次；一直这样就把这句发给我看。';
  }
  final host = RegExp(r"Failed host lookup: '([^']+)'").firstMatch(raw);
  if (host != null) {
    return '没连上手帐：解析不了 ${host.group(1)}。\n'
        '手机 Tailscale 可能断开了，关一下再开，或者换个网络，然后重发一次。';
  }
  if (raw.contains('Connection refused') ||
      raw.contains('Connection timed out') ||
      raw.contains('SocketException') ||
      raw.contains('connection error')) {
    return '没连上手帐：手机到家里那台电脑的路不通。\n检查 Tailscale / 网络，再发一次。';
  }
  if (raw.contains('401') || raw.contains('403')) {
    return '手帐没认这台设备。\n回主界面下拉刷新，或者重新装一次包。';
  }
  final m = RegExp(r'message: ([^,)]+)').firstMatch(raw);
  final why = m?.group(1)?.trim();
  return (why == null || why.isEmpty) ? '这次没跑完，再发一次试试。' : '这次没跑完：$why\n再发一次试试。';
}

/// 模型偶尔会在结尾把上一段又念一遍（工具轮之后尤其容易）。
/// 只收拾「最后两段去掉空白后一模一样」这一种，别猜它想说什么。
String dedupeTail(String text) {
  final trimmed = text.trimRight();
  if (trimmed.isEmpty) return text;
  final blocks = trimmed.split(RegExp(r'\n\s*\n'));
  if (blocks.length >= 2) {
    final last = blocks.last.trim();
    final prev = blocks[blocks.length - 2].trim();
    if (last.isNotEmpty && last == prev) {
      blocks.removeLast();
      return blocks.join('\n\n');
    }
  }
  final lines = trimmed.split('\n');
  if (lines.length >= 2) {
    final last = lines.last.trim();
    final prev = lines[lines.length - 2].trim();
    if (last.isNotEmpty && last == prev) {
      lines.removeLast();
      return lines.join('\n');
    }
  }
  return text;
}

class _Bubble {
  final bool me;
  String text;

  /// 说这句话时带的照片（已经是压缩过的字节）。历史回放时从 ImagePart 还原。
  final Uint8List? image;

  /// 说这句话的时间。历史回放时没有，就不画。
  final DateTime? at;
  final List<ProcessStep> steps = [];
  bool failed = false;

  /// 这条回复里递过的卡片。存在气泡上而不是 state 里，是为了跟消息一起
  /// 顺序重画——她发完这句、小花递张卡、再说两句，次序不能乱。
  final List<HandCard> cards = [];

  /// 这一轮里要她点头的事。留在气泡上而不是弹层里：她切出去再回来，
  /// 或者实时流断了在后台轮询，都还能在聊天里补上这张卡。
  final List<AskPrompt> asks = [];

  _Bubble(this.me, this.text, {this.at, this.image});
}

/// 聊天里的一张「等你点头」卡。status: pending / allowed / denied / expired。
class AskPrompt {
  AskPrompt({
    required this.id,
    required this.tool,
    required this.label,
    required this.preview,
    this.status = 'pending',
  });

  final String id;
  final String tool;
  final String label;
  final String preview;
  String status;

  bool get pending => status == 'pending';

  static AskPrompt? fromJson(Map<String, dynamic> raw) {
    final id = raw['id'];
    if (id is! String || id.isEmpty) return null;
    return AskPrompt(
      id: id,
      tool: (raw['tool'] as String?) ?? '',
      label: (raw['label'] as String?) ?? '',
      preview: (raw['preview'] as String?) ?? '',
      status: (raw['status'] as String?) ?? 'pending',
    );
  }
}

/// 手机上能写文件的地方（由 MainActivity 那边告诉我们）。
const MethodChannel _paths = MethodChannel('com.lightwick.handbook/paths');

class _AgentPageState extends State<AgentPage> with WidgetsBindingObserver {
  /// 带工具的档才有这个；纯聊天档是 null。
  StatefulAgent? _agent;
  StateStorage? _storage;
  MemoryClient? _memory;
  SessionStore? _store;

  String _digest = '';
  String _memoryBlock = '';
  String? _agentDir;
  String _model = kDefaultAgentModel;

  /// 选过的模型记在这儿：新对话默认用它，老会话自己的记在 ChatSession.model。
  String _defaultModel = kDefaultAgentModel;

  List<AgentModel> _models = const [AgentModel.fallback];

  /// 现在只剩一种身份：带工具的 agent。选档位那套已经并成「选模型」了。
  List<ChatProfile> _profiles = const [ChatProfile.fallback];
  String _profileKey = 'work';
  List<ChatSession> _sessions = const [];
  String _sessionId = '';

  /// 纯聊天档说过的话。带工具的档用 agent 自己的 history。
  List<Map<String, dynamic>> _plain = [];

  List<_Bubble> _bubbles = [];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _followLatest = true;
  bool _tailQueued = false;
  bool _booting = true;
  bool _busy = false;

  /// 输入框上方的「深度思考」开关：打开后过程面板默认摊开（只是显示偏好）。
  bool _showProcess = false;

  void _toggleShowProcess() {
    setState(() => _showProcess = !_showProcess);
  }

  /// 这一跑还能不能继续：她说停就停，插话也走这条路。
  final StopSignal _stop = StopSignal();

  /// 跑着的时候她又说了一句，等这一跑收住再发出去。
  String? _steer;

  /// 选好还没发出去的那张图，和它是什么格式。
  Uint8List? _shot;
  String _shotMime = 'image/jpeg';

  /// 选好还没发出去的文件（docx/pdf/xlsx…）。图走 _shot，别混在一起：
  /// 图是给模型「看」的，文件是让内核落盘、她再用 read_file 读的。
  Uint8List? _fileBytes;
  String _fileName = '';
  final ImagePicker _picker = ImagePicker();

  /// 对话列表里那句搜索。
  final TextEditingController _sessionSearch = TextEditingController();
  String _sessionQuery = '';


  /// 会话抽屉挂在这个 Scaffold 上：左上角三条杠、左缘右滑都能拉出来。
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  String? _bootError;
  _Bubble? _live;

  /// 平滑出字：`_revealing` 这条气泡的正文只画前 `_revealShown` 个字。
  Timer? _revealClock;
  _Bubble? _revealing;
  int _revealShown = 0;
  final _smooth = SmoothReveal();

  int _shownFor(_Bubble b) => identical(b, _revealing)
      ? (_revealShown < b.text.length ? _revealShown : b.text.length)
      : b.text.length;

  void _startReveal(_Bubble b) {
    _revealClock?.cancel();
    _revealClock = null;
    _revealing = b;
    _revealShown = 0;
    _revealClock = Timer.periodic(
      const Duration(milliseconds: 50),
      (_) => _tickReveal(),
    );
  }

  void _tickReveal() {
    final b = _revealing;
    if (!mounted || b == null) {
      _stopReveal();
      return;
    }
    final target = b.text.length;
    if (_revealShown >= target) {
      // 字都放完了：还在跑就等下一块，跑完了收工。
      if (!_busy) _stopReveal();
      return;
    }
    _revealShown += _smooth.nextPick(target - _revealShown);
    if (_revealShown >= target && !_busy) {
      _stopReveal();
      return;
    }
    setState(() {});
    _toBottom();
  }

  void _stopReveal() {
    if (_revealClock == null && _revealing == null) return;
    _revealClock?.cancel();
    _revealClock = null;
    _revealing = null;
    if (mounted) setState(() {});
  }

  /// 内核收件箱：前台才轮询，取到一条先挂横幅，她点开才变气泡、标已读。
  InboxClient? _inbox;
  InboxNudge? _nudge;
  Timer? _inboxTimer;
  String _inboxAfter = '';
  bool _foreground = true;

  ChatProfile get _profile => _profiles.firstWhere(
    (p) => p.key == _profileKey,
    orElse: () => _profiles.isEmpty ? ChatProfile.fallback : _profiles.first,
  );

  CoreChat? _core;

  /// 她退出去 / App 被杀时，内核会把那一轮跑完。回到页面先问一句：
  /// 还在跑就接着看它（每 1.2 秒拉一次全文），跑完了就把断掉的尾巴补上。
  Timer? _runPoll;
  CoreChat? _runWatch;
  bool _watching = false;

  /// 已经弹过（或正在弹）的确认，避免轮询每拍重复弹。
  static const _backgroundStep = '还在后台跑';

  ChatSession? get _session {
    for (final s in _sessions) {
      if (s.id == _sessionId) return s;
    }
    return null;
  }

  bool _initialSent = false;

  /// 面板递进来的标题，只用在第一条消息上。
  String? _pendingTitle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final t = (widget.initialTitle ?? '').trim();
    _pendingTitle = t.isEmpty ? null : t;
    _boot();
  }

  /// 面板递进来的话术：开机装好会话后当第一条消息发出去。
  Future<void> _sendInitial() async {
    final prompt = (widget.initialPrompt ?? '').trim();
    if (prompt.isEmpty || _initialSent) return;
    _initialSent = true;
    _input.text = prompt;
    try {
      await _send();
    } catch (_) {
      // 面板递话失败不该把开机流程一起带下去，小助手里还能手动再问。
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _inboxTimer?.cancel();
    _revealClock?.cancel();
    if (widget.inbox == null) _inbox?.close();
    // 离开这串对话时让服务端收个尾（补最终摘要、编今天）。不 await：
    // 页面已经在拆了，发出去就行，失败也不影响。
    unawaited(
      MemoryClient(baseUrl: kBaseUrl, token: kPanelKey).sessionEnd(_sessionId),
    );
    // 后台那一轮留给内核跑完：这里只停止看，不发按停。
    _runPoll?.cancel();
    _runWatch?.close();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    try {
      final dir = await _paths.invokeMethod<String>('filesDir');
      if (dir == null || dir.isEmpty) throw StateError('拿不到可写目录');
      final agentDir = '$dir/agent';

      // 模型清单是网络请求，和本地那些活并行做——它失败也不挡开机。
      final modelsFuture = widget.models != null
          ? Future<List<AgentModel>>.value(widget.models!)
          : AgentModels.load();
      final storage = FileStateStorage(agentDir);
      final store = SessionStore(agentDir);
      var first = store.load();
      final models = await modelsFuture;

      // 没有会话就开一个；索引坏了也兜得住。
      if (first.isEmpty) {
        final id = SessionStore.newId();
        first = [
          ChatSession(
            id: id,
            title: '新对话',
            updated: DateTime.now().millisecondsSinceEpoch,
            profile: 'work',
          ),
        ];
        store.save(first, current: id);
      }

      var model = _loadModel(agentDir, models);
      if (!models.any((m) => m.id == model)) {
        model = models.any((m) => m.id == kDefaultAgentModel)
            ? kDefaultAgentModel
            : models.first.id;
      }
      _defaultModel = model;
      String current = store.current ?? '';
      if (current.isEmpty || !first.any((s) => s.id == current)) {
        current = first.first.id;
      }

      if (!mounted) return;
      setState(() {
        _storage = storage;
        _memory = MemoryClient(baseUrl: kBaseUrl, token: kPanelKey);
        _store = store;
        _agentDir = agentDir;
        _models = models;
        _sessions = List<ChatSession>.from(first);
        _sessionId = current;
        _model = model;
        _booting = false;
      });
      unawaited(_refreshMemoryBlock());
      _startInboxPolling();
      await _loadSession(current);
      store.save(_sessions, current: current);
      _toBottom();
      await _sendInitial();
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _bootError = '$err';
        _booting = false;
      });
    }
  }

  /// 前台每 90 秒问一次内核；后台/离开页面就停。巡检本身默认是关的，
  /// 这里只是来取，取不到空数组也什么都不做。
  void _startInboxPolling() {
    if (!widget.pollInbox) return;
    _inbox ??= widget.inbox ?? InboxClient(baseUrl: kBaseUrl, token: kPanelKey);
    _inboxTimer?.cancel();
    if (!_foreground) return;
    _inboxTimer = Timer.periodic(const Duration(seconds: 90), (_) {
      unawaited(_pollInbox());
    });
    unawaited(_pollInbox());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) {
      _startInboxPolling();
      // 退出去那会儿内核可能已经跑完（或还在跑）：回来补看一次。
      unawaited(_resumeRun());
    } else {
      _inboxTimer?.cancel();
      _inboxTimer = null;
    }
  }

  Future<void> _pollInbox() async {
    final client = _inbox;
    if (client == null || !_foreground || !mounted) return;
    // 上一条还没点开就先不叠新的；她点开后下一次轮询再取下一条。
    if (_nudge != null) return;
    final rows = await client.fetch(after: _inboxAfter);
    if (!mounted || rows.isEmpty || _nudge != null) return;
    setState(() => _nudge = rows.first);
    _inboxAfter = rows.first.id;
  }

  /// 点开横幅：话落进对话里，再告诉内核这条读过了。
  Future<void> _openNudge() async {
    final nudge = _nudge;
    if (nudge == null) return;
    setState(() {
      _nudge = null;
      _bubbles.add(_Bubble(false, nudge.text, at: DateTime.now()));
    });
    unawaited(_persist());
    _toBottom(force: true);
    unawaited(_inbox?.markRead(nudge.id) ?? Future<bool>.value(false));
  }

  /// 「先不看」：本次不再弹，但服务端仍算未读——下次打开 App 还会提。
  void _dismissNudge() {
    if (!mounted || _nudge == null) return;
    setState(() => _nudge = null);
  }

  /// 能在这台手机上带工具跑的模型。服务端还没给 tools 字段时，全留着。
  List<AgentModel> get _toolModels {
    final rows = _models.where((m) => m.tools).toList(growable: false);
    return rows.isEmpty ? _models : rows;
  }

  /// 这个会话该用哪个模型：它自己记着就用它，老会话没记过就跟默认走；
  /// 记的那个已经不在清单里（模型被撤了）就退回默认。
  String _modelFor(String id) {
    final i = _sessions.indexWhere((s) => s.id == id);
    final own = i >= 0 ? _sessions[i].model.trim() : '';
    return _portable(own.isEmpty ? _defaultModel : own);
  }

  /// 只挑能带工具的；挑不到就默认，再挑不到第一家。
  String _portable(String ref) {
    final pool = _toolModels;
    if (ref.isNotEmpty && pool.any((m) => m.id == ref)) return ref;
    if (pool.any((m) => m.id == kDefaultAgentModel)) return kDefaultAgentModel;
    return pool.isEmpty ? kDefaultAgentModel : pool.first.id;
  }

  /// 把一个会话装进页面：先读本地那份，再问内核有没有没跑完的一轮。
  Future<void> _loadSession(String id) async {
    _stopWatching();
    await _loadSessionLocal(id);
    unawaited(_watchRun(id));
  }

  /// 把一个会话的内容装进页面：带工具的档翻 agent 状态，纯聊天的档翻消息表。
  Future<void> _loadSessionLocal(String id) async {
    final storage = _storage;
    final store = _store;
    if (storage == null || store == null) return;
    _model = _modelFor(id);

    final saved = store.readChat(id);
    if (saved.isNotEmpty) {
      if (!mounted) return;
      final bubbles = <_Bubble>[
        for (final row in saved)
          _Bubble(
            row['me'] == true,
            (row['text'] ?? '').toString(),
            at: _timeFromIso(row['at'] as String?),
            image: _imageOfRow(row),
          ),
      ];
      for (var i = 0; i < saved.length; i++) {
        final steps = saved[i]['steps'];
        if (steps is List) {
          for (final row in steps) {
            if (row is Map) {
              bubbles[i].steps.add(
                ProcessStep((row['label'] ?? '').toString())
                  ..done = row['done'] != false,
              );
            }
          }
        }
      }
      _restoreCards(bubbles);
      setState(() {
        _digest = '';
        _agent = null;
        _plain = [];
        _bubbles = bubbles;
      });
      return;
    }

    // 换内核之前的老会话：还在 agent 状态里躺着，迁一次到 chat 记录。
    try {
      final state = await storage.loadOrCreate(id, null);
      final bubbles = _historyOf(state);
      if (bubbles.isNotEmpty) {
        _restoreCards(bubbles);
        if (mounted) {
          setState(() {
            _digest = '';
            _agent = null;
            _plain = [];
            _bubbles = bubbles;
          });
          await _persist(bump: false);
        }
        return;
      }
    } catch (_) {}

    final plain = store.readPlain(id).toList();
    if (!mounted) return;
    setState(() {
      _agent = null;
      _digest = '';
      _plain = plain;
      _bubbles = [
        for (final m in plain)
          _Bubble(m['me'] == true, (m['text'] ?? '').toString()),
      ];
    });
  }

  /// 卡片跟气泡分开存，按序号挂回去。历史里那条回复若已经空掉（只调了工具
  /// 没说话），序号对不上，就补一条空回复把卡挂上，别让卡凭空消失。
  void _restoreCards(List<_Bubble> bubbles) {
    final store = _store;
    if (store == null) return;
    final saved = store.readCards(_sessionId);
    if (saved.isEmpty) return;
    final keys = saved.keys.toList()..sort();
    for (final i in keys) {
      final rows = saved[i] ?? const [];
      final cards = <HandCard>[
        for (final row in rows)
          if (row is Map) HandCard.fromJson(row),
      ];
      if (cards.isEmpty) continue;
      if (i >= 0 && i < bubbles.length) {
        bubbles[i].cards.addAll(cards);
      } else {
        final extra = _Bubble(false, '');
        extra.cards.addAll(cards);
        bubbles.add(extra);
      }
    }
  }

  DateTime? _timeFromIso(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  Uint8List? _imageOfRow(Map<String, dynamic> row) {
    final raw = row['image'];
    if (raw is! String || raw.isEmpty) return null;
    try {
      return base64Decode(raw);
    } catch (_) {
      return null;
    }
  }

  /// 消息里的时间戳是微秒，转成本地时间；坏值就当没有。
  DateTime? _timeOf(int? stamp) {
    if (stamp == null || stamp <= 0) return null;
    try {
      return DateTime.fromMicrosecondsSinceEpoch(stamp);
    } catch (_) {
      return null;
    }
  }

  /// 把存在本机的历史翻成气泡。工具来回是过程的中间态，回头看不重要，只留人和它说的话。
  List<_Bubble> _historyOf(AgentState state) {
    final out = <_Bubble>[];
    for (final m in state.history.messages) {
      if (m is UserMessage) {
        final text = m.contents
            .whereType<TextPart>()
            .map((p) => p.text)
            .join('\n')
            .trim();
        final parts = m.contents.whereType<ImagePart>();
        Uint8List? shot;
        if (parts.isNotEmpty && parts.first.base64Data.isNotEmpty) {
          try {
            shot = base64Decode(parts.first.base64Data);
          } catch (_) {
            shot = null;
          }
        }
        if (text.isNotEmpty || shot != null) {
          out.add(_Bubble(true, text, at: _timeOf(m.timestamp), image: shot));
        }
      } else if (m is ModelMessage) {
        final text = (m.textOutput ?? '').trim();
        if (text.isNotEmpty) {
          out.add(_Bubble(false, text, at: _timeOf(m.timestamp)));
        }
      }
    }
    return out;
  }

  void _toBottom({bool force = false}) {
    if (force) _followLatest = true;
    if (!_followLatest || _tailQueued) return;
    _tailQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tailQueued = false;
      if (!mounted || !_followLatest || !_scroll.hasClients) return;
      final position = _scroll.position;
      if (!position.hasContentDimensions || position.extentAfter < 0.5) return;
      position.jumpTo(position.maxScrollExtent);
    });
    // 视口通知可能在布局之后送达（例如键盘尺寸变化）。
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _trackReading(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      _followLatest = notification.metrics.extentAfter <= ConduitSkin.followSlop;
    } else if (notification is ScrollEndNotification &&
        notification.metrics.extentAfter <= ConduitSkin.followSlop) {
      _followLatest = true;
    }
    return false;
  }

  static String _stepLabel(FunctionCall call) {
    String arg(String key) {
      try {
        final m = jsonDecode(call.arguments);
        if (m is Map) return (m[key] ?? '').toString();
      } catch (_) {}
      return '';
    }

    switch (call.name) {
      case 'list_notes':
        return '翻最近 ${arg('days').isEmpty ? '7' : arg('days')} 天的便笺';
      case 'read_note':
        return '读一篇便笺';
      case 'search':
        return '搜「${arg('q')}」';
      case 'list_reports':
        return '看报告目录';
      case 'remember':
        return '记着一件事';
      case 'recall_memory':
        return '翻记着的事';
      case 'web_search':
        return '搜网上「${arg('q')}」';
      case 'read_file':
        final path = arg('path');
        return path.isEmpty ? '看工作区文件' : '看 ${path.split('/').last}';
      case 'write_note':
        return '记一条便笺';
      case 'stock_query':
        final code = arg('code');
        return code.isEmpty ? '查股票总览' : '查 $code';
      case 'make_report':
        return '生成报告页';
      case 'todo':
        switch (arg('action')) {
          case 'add':
            return '加一条待办';
          case 'done':
            return '划掉一条待办';
          default:
            return '看还有什么事';
        }
      default:
        return call.name;
    }
  }

  /// 服务端把卡建好、回调到这里：挂到正在长的那条回复上，立刻画出来，
  /// 顺手落盘（cards 侧车），别等这轮说完。
  void _onCard(HandCard card) {
    final live = _live;
    if (live == null) return;
    live.cards.add(card);
    if (mounted) setState(() {});
    _toBottom(force: true);
    unawaited(_persist(bump: false));
  }

  /// 点选项：拼成一句话发回去，和网页端 card 里的拼法一致。
  void _pickCard(HandCard card, HandCardOption option) {
    if (_busy) return;
    _sendText(card.messageFor(option));
  }

  void _sendText(String text) {
    final body = text.trim();
    if (body.isEmpty) return;
    _input.text = body;
    _send();
  }

  /// 能发给小花的文件类型：文档交给内核落盘，她再用 read_file 读正文。
  static const _fileExt = ['docx', 'pdf', 'xlsx', 'pptx', 'txt', 'md', 'csv', 'json'];

  /// 加号：拍一张、从相册挑一张，或者发个文件。
  Future<void> _attach() async {
    if (_busy || _booting) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('拍一张'),
              onTap: () => Navigator.of(sheet).pop('camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('从相册挑'),
              onTap: () => Navigator.of(sheet).pop('gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.attach_file_rounded),
              title: const Text('发文件'),
              subtitle: const Text('Word、PDF、Excel、txt，最大 12MB'),
              onTap: () => Navigator.of(sheet).pop('file'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'file') {
      await _pickFile();
      return;
    }
    await _attachImage(
      choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
    );
  }

  /// 从系统文件选择器挑一个文件，内容读成字节先挂住，点发送才带走。
  Future<void> _pickFile() async {
    try {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: _fileExt,
        withData: true,
        allowMultiple: false,
      );
      if (res == null || res.files.isEmpty) return;
      final picked = res.files.first;
      final bytes = picked.bytes ??
          (picked.path == null ? null : await File(picked.path!).readAsBytes());
      if (bytes == null || bytes.isEmpty) {
        _toast('文件是空的，没取到内容');
        return;
      }
      if (bytes.length > 12 * 1024 * 1024) {
        _toast('文件超过 12MB，先截一段或压一下再发');
        return;
      }
      if (!mounted) return;
      setState(() {
        _fileBytes = bytes;
        _fileName = picked.name;
        _shot = null;
      });
    } catch (err) {
      if (!mounted) return;
      _toast('文件没取到：$err');
    }
  }

  Future<void> _attachImage(ImageSource source) async {
    if (_busy || _booting) return;
    try {
      // 先压一道：手机上原图动辄 5MB，传过去既慢又容易撞上游的上限。
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) return;
      final name = picked.name.toLowerCase();
      final mime = name.endsWith('.png')
          ? 'image/png'
          : name.endsWith('.webp')
          ? 'image/webp'
          : 'image/jpeg';
      if (!mounted) return;
      setState(() {
        _shot = bytes;
        _shotMime = mime;
        _fileBytes = null;
        _fileName = '';
      });
    } catch (err) {
      if (!mounted) return;
      _toast('图没取到：$err');
    }
  }

  static String _fileMime(String name) {
    final ext = name.toLowerCase().split('.').last;
    switch (ext) {
      case 'pdf':
        return 'application/pdf';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'csv':
        return 'text/csv';
      case 'json':
        return 'application/json';
      case 'md':
        return 'text/markdown';
      default:
        return 'text/plain';
    }
  }

  void _clearShot() => setState(() {
        _shot = null;
        _fileBytes = null;
        _fileName = '';
      });

  Future<void> _send() async {
    if (_busy) return;
    final text = _input.value.text.trim();
    final shot = _shot;
    final mime = _shotMime;
    final bytes = _fileBytes;
    final fileName = _fileName;
    if (text.isEmpty && shot == null && bytes == null) return;
    // 带了图或文件，就不让她把附件丢掉；话可以不说。
    final said = text.isNotEmpty
        ? text
        : shot != null
        ? '（看这张图）'
        : '（看这个文件）';
    // 本地回显把文件名带上：内核那边记的是「[文件] 名字」，两边看起来一致。
    final shown = bytes == null ? said : '$said\n📎 $fileName';

    _input.clear();
    _stop.reset();
    setState(() {
      _shot = null;
      _fileBytes = null;
      _fileName = '';
      _bubbles.add(_Bubble(true, shown, at: DateTime.now(), image: shot));
      _live = _Bubble(false, '', at: DateTime.now());
      _bubbles.add(_live!);
      _busy = true;
      // 纯聊天档先把这句落进消息表——万一后面断了，她问过的话不该跟着消失。
      if (!_profile.runsOnDevice) {
        _plain = [
          ..._plain,
          {'me': true, 'text': text},
        ];
      }
    });
    _startReveal(_live!);
    _toBottom(force: true);
    // 先把她问的那句落盘：这轮要是跑到一半 App 被杀，回来还能对上号。
    unawaited(_persist(bump: false));
    _touchSession(
      title: _pendingTitle ??
          titleOf(text.isNotEmpty ? text : (bytes != null ? '一个文件' : '一张照片')),
    );
    _pendingTitle = null;

    final live = _live!;
    var lastPaint = DateTime.now();
    void paint({bool force = false}) {
      final now = DateTime.now();
      if (!force && now.difference(lastPaint).inMilliseconds < 60) return;
      lastPaint = now;
      if (mounted) {
        setState(() {});
        _toBottom();
      }
    }

    try {
      await _runCore(
        said,
        live,
        paint,
        image: shot,
        mime: mime,
        files: bytes == null
            ? null
            : [
                {
                  'name': fileName,
                  'mime': _fileMime(fileName),
                  'base64': base64Encode(bytes),
                },
              ],
      );
    } catch (err) {
      if (_stop.stopped) {
        // 她自己按的停，不是断线：留着半截话，别标红。
        debugPrint('agent stopped by hand');
      } else {
        live.failed = true;
        debugPrint('agent error: $err');
        // 上一轮还在内核里跑（或路抖了一下）：说清楚，别让她以为白问。
        final msg = err is CoreError && err.status == 409
            ? '上一轮还在后台跑（你退出去时它没停），等它说完再发。'
            : humanError(err);
        live.text = live.text.isEmpty ? msg : '${live.text}\n\n（后面断了）$msg';
      }
    } finally {
      if (live.text.trim().isEmpty && live.steps.isEmpty) {
        live.text = _stop.stopped ? '（停在这儿了）' : '（这次没说话，再问一次试试）';
      }
      // 断了的半截话也留着，不然回头只看见自己问了一句没人应。
      if (!_profile.runsOnDevice && live.text.trim().isNotEmpty) {
        _plain = [
          ..._plain,
          {'me': false, 'text': live.text},
        ];
      }
      await _persist();
      if (mounted) {
        setState(() {
          _busy = false;
          _live = null;
        });
        _toBottom();
      }
      // 这一轮也报给记忆：网页和手机共用同一本「今天」。
      final mem = _memory;
      if (mem != null && live.text.trim().isNotEmpty) {
        unawaited(mem.reportTurn(text, live.text, sid: _sessionId));
        unawaited(_refreshMemoryBlock());
      }
      // 跑着的时候她插了一句：这一跑收住了，接着把这句发出去。
      final queued = _steer;
      _steer = null;
      if (queued != null && mounted) _sendText(queued);
    }
  }

  /// 停止键：这一跑收住，半截话留下。
  Future<void> _refreshMemoryBlock() async {
    final m = _memory;
    if (m == null) return;
    final text = await m.block();
    if (!mounted || text == _memoryBlock) return;
    setState(() => _memoryBlock = text);
  }

  void _stopRun() {
    if (!_busy || _stop.stopped) return;
    _stop.stop();
    _core?.close();
    // 看的是内核里那一轮（SSE 早断了）：得让它自己收。
    if (_watching) unawaited(_stopWatchingRun());
    if (mounted) setState(() {});
  }

  /// 输入框右下角那颗键：跑着的时候，空着就是停，有字就是「插一句」。
  void _steerOrStop() {
    if (!_busy) {
      _send();
      return;
    }
    final text = _input.value.text.trim();
    if (text.isEmpty) {
      _stopRun();
      return;
    }
    _steer = text;
    _input.clear();
    _stopRun();
  }

  // ── 退出去之后：内核还在跑的那一轮 ─────────────────────────────

  /// 把一个会话装进页面之后的第二件事：问内核这一轮还在不在跑。
  Future<void> _watchRun(String id) async {
    if (_busy || _booting || id != _sessionId) return;
    final client = CoreChat(baseUrl: kBaseUrl, token: kPanelKey);
    _runWatch = client;
    try {
      final run = await client.runStatus(id);
      if (!mounted || id != _sessionId || _busy) return;
      if (run == null) return;
      if (run.running) {
        _startWatching(id, run);
      } else {
        _settleRun(run);
      }
    } catch (_) {
      // 内核没起来 / 路不通：不打扰，照旧看本地那份。
    } finally {
      if (!_watching && identical(_runWatch, client)) {
        _runWatch = null;
        client.close();
      }
    }
  }

  /// 从后台回来：上一轮也许还在跑、也许刚跑完，补看一次。
  Future<void> _resumeRun() async {
    if (_busy || _booting || _watching) return;
    final id = _sessionId;
    if (id.isEmpty || _store == null) return;
    await _watchRun(id);
  }

  /// 内核还在跑：把它当成直播接上（她走掉那会儿 SSE 已经断了）。
  void _startWatching(String id, CoreRun run) {
    if (!mounted || id != _sessionId) return;
    final tail = _tailFor(run);
    if (tail == null && run.asked.trim().isNotEmpty) {
      _bubbles.add(_Bubble(true, run.asked, at: DateTime.now()));
    }
    final live = tail ?? _Bubble(false, '', at: DateTime.now());
    setState(() {
      live.text = run.text;
      live.failed = false;
      live.steps
        ..clear()
        ..addAll([for (final label in run.tools) ProcessStep(label)..done = true])
        ..add(ProcessStep(_backgroundStep));
      for (final card in run.cards) {
        if (!live.cards.any((c) => c.id == card.id)) live.cards.add(card);
      }
      if (!_bubbles.contains(live)) _bubbles.add(live);
      _live = live;
      _busy = true;
      _watching = true;
    });
    _toBottom(force: true);
    _runPoll?.cancel();
    _runPoll = Timer.periodic(
      const Duration(milliseconds: 1200),
      (_) => unawaited(_pollRun(id)),
    );
  }

  Future<void> _pollRun(String id) async {
    final client = _runWatch;
    final live = _live;
    if (client == null || live == null || !_watching || id != _sessionId) return;
    CoreRun? fetched;
    try {
      fetched = await client.runStatus(id);
    } catch (_) {
      return; // 偶尔一次不通：下一拍再试，不把已经说出来的话弄没。
    }
    if (!mounted || id != _sessionId || !_watching || !identical(_live, live)) return;
    final run = fetched;
    if (run == null) {
      await _finishWatching(note: '这一轮的记录找不到了');
      return;
    }
    setState(() {
      live.text = run.text;
      live.steps
        ..clear()
        ..addAll([for (final label in run.tools) ProcessStep(label)..done = true])
        ..add(ProcessStep(_backgroundStep));
      for (final card in run.cards) {
        if (!live.cards.any((c) => c.id == card.id)) live.cards.add(card);
      }
    });
      for (final raw in run.asks) {
        final prompt = AskPrompt.fromJson(raw);
        if (prompt == null) continue;
        final i = live.asks.indexWhere((a) => a.id == prompt.id);
        if (i < 0) {
          live.asks.add(prompt);
        } else {
          live.asks[i].status = prompt.status;
        }
      }
    _toBottom();
    if (!run.running) await _finishWatching(run: run);
  }

  /// 收住：「还在后台跑」那一步摘掉，落最终全文，接着平常的收尾。
  Future<void> _finishWatching({CoreRun? run, String? note}) async {
    _runPoll?.cancel();
    _runPoll = null;
    _watching = false;
    final client = _runWatch;
    _runWatch = null;
    client?.close();
    final live = _live;
    if (live != null) {
      live.steps.removeWhere((s) => s.label == _backgroundStep);
      if (run != null) {
        if (run.text.trim().isNotEmpty) live.text = run.text;
        live.failed = run.failed;
        final why = (run.error ?? '').trim();
        if (why.isNotEmpty && live.text.trim().isEmpty) {
          live.text = '（这次没跑完：$why）';
        }
      }
      if (note != null) {
        live.failed = true;
        live.text = live.text.trim().isEmpty ? note : '${live.text}\n\n$note';
      }
      if (live.text.trim().isEmpty && live.steps.isEmpty && live.cards.isEmpty) {
        _bubbles.remove(live);
      }
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _live = null;
      });
      _toBottom();
    }
    await _persist();
    final mem = _memory;
    if (mem != null && live != null && live.text.trim().isNotEmpty) {
      unawaited(mem.reportTurn(run?.asked ?? '', live.text, sid: _sessionId));
    }
    final queued = _steer;
    _steer = null;
    if (queued != null && mounted) _sendText(queued);
  }

  /// 回来时这一轮已经跑完了：把本地断掉的尾巴换成内核里的全文。
  void _settleRun(CoreRun run) {
    final text = run.text.trim();
    if (text.isEmpty) {
      if (run.failed) _noteRunEnd('（这次没跑完${_why(run)}）');
      return;
    }
    final tail = _tailFor(run);
    if (tail == null) {
      setState(() {
        if (run.asked.trim().isNotEmpty) {
          _bubbles.add(_Bubble(true, run.asked, at: DateTime.now()));
        }
        _bubbles.add(_bubbleOf(run));
      });
      unawaited(_persist(bump: false));
      _toBottom(force: true);
      return;
    }
    if (_localPartOf(tail.text) == text) return;
    setState(() {
      tail.text = text;
      tail.failed = false;
      _mergeRun(tail, run);
    });
    unawaited(_persist(bump: false));
    _toBottom();
  }

  _Bubble _bubbleOf(CoreRun run) {
    final b = _Bubble(false, run.text.trim(), at: DateTime.now());
    _mergeRun(b, run);
    return b;
  }

  /// 工具步骤和卡：按 label / id 去重，别重复摆。
  void _mergeRun(_Bubble b, CoreRun run) {
    for (final label in run.tools) {
      if (!b.steps.any((s) => s.label == label)) {
        b.steps.add(ProcessStep(label)..done = true);
      }
    }
    for (final card in run.cards) {
      if (!b.cards.any((c) => c.id == card.id)) b.cards.add(card);
    }
  }

  /// 本地这一轮的回答气泡：她问的那句之后那一条。找不到就 null。
  _Bubble? _tailFor(CoreRun run) {
    final asked = run.asked.trim();
    if (asked.isNotEmpty) {
      for (var i = _bubbles.length - 1; i >= 0; i--) {
        final b = _bubbles[i];
        if (!b.me) continue;
        final local = _localPartOf(b.text);
        final same = local.isEmpty || asked.startsWith(local) || local.startsWith(asked);
        if (!same) continue;
        for (var j = i + 1; j < _bubbles.length; j++) {
          if (!_bubbles[j].me) return _bubbles[j];
        }
        return null;
      }
    }
    final last = _bubbles.isNotEmpty && !_bubbles.last.me ? _bubbles.last : null;
    if (last == null) return null;
    final local = _localPartOf(last.text);
    final full = run.text.trim();
    if (local.isEmpty || full.startsWith(local) || local.startsWith(full)) {
      return last;
    }
    return null;
  }

  /// 本地那条断了的尾巴带着「（后面断了）…」的追注：比前缀时先去掉。
  static String _localPartOf(String text) {
    final cut = text.indexOf('（后面断了）');
    return (cut < 0 ? text : text.substring(0, cut)).trim();
  }

  String _why(CoreRun run) {
    final why = (run.error ?? '').trim();
    return why.isEmpty ? '' : '：$why';
  }

  /// 没有文字可补时，至少说一声这一轮没走完（同一句只留一条）。
  void _noteRunEnd(String note) {
    if (_bubbles.isNotEmpty && !_bubbles.last.me && _bubbles.last.text == note) return;
    setState(() => _bubbles.add(_Bubble(false, note, at: DateTime.now())));
    unawaited(_persist(bump: false));
    _toBottom(force: true);
  }

  void _stopWatching() {
    _runPoll?.cancel();
    _runPoll = null;
    _watching = false;
    _runWatch?.close();
    _runWatch = null;
  }

  /// 按停后台那一轮：SSE 早断了，得让内核自己收。
  Future<void> _stopWatchingRun() async {
    final client = _runWatch;
    final id = _sessionId;
    try {
      await client?.stopRun(id);
    } catch (_) {
      // 已经停了 / 路不通：下面这一拉会说明白。
    }
    // 停完再拉一次：把内核已经说出来的最后几个字补上。
    await _pollRun(id);
    if (_watching) await _finishWatching();
  }

  /// 和内核说话：一句话发过去，SSE 回来什么画什么。
  ///
  /// 工具在服务端跑，所以这里不再有 Dart 循环；这一层只做三件事：
  /// 把字接上、把「她动手了」折成过程步骤、把要她点头的请求交给闸门弹层。
  Future<void> _runCore(
    String text,
    _Bubble live,
    void Function({bool force}) paint, {
    Uint8List? image,
    String mime = 'image/jpeg',
    List<Map<String, String>>? files,
  }) async {
    final core = CoreChat(baseUrl: kBaseUrl, token: kPanelKey);
    _core = core;
    live.steps.clear();
    ProcessStep? open;
    try {
      await core.stream(
        sid: _sessionId,
        text: text.trim(),
        // 这串对话的药丸上写着哪只，就真让内核用哪只。
        model: _model,
        // 深度思考开着，就让后端把这一轮设成 high 档推理。
        reasoning: _showProcess ? 'high' : null,
        imageBase64: image == null ? null : base64Encode(image),
        imageMime: mime,
        files: files,
        onEvent: (event) {
          if (event.done || event.error != null) return;
          if (event.text != null && event.text!.isNotEmpty) {
            live.text += event.text!;
            paint();
            return;
          }
          if (event.card != null) {
            live.cards.add(event.card!);
            paint(force: true);
            return;
          }
          if (event.tool != null) {
            open?.done = true;
            open = ProcessStep(event.tool!);
            live.steps.add(open!);
            if (live.text.trim().isNotEmpty && !live.text.endsWith('\n'))
              live.text = '${live.text}\n';
            paint(force: true);
            return;
          }
          if (event.isAsk) {
            open?.done = true;
            open = ProcessStep(
              event.askLabel!.isEmpty ? '等她点头' : event.askLabel!,
            );
            live.steps.add(open!);
            final prompt = AskPrompt(
              id: event.askId!,
              tool: event.askTool ?? '',
              label: event.askLabel ?? '',
              preview: event.askPreview ?? '',
            );
            if (!live.asks.any((a) => a.id == prompt.id)) {
              live.asks.add(prompt);
            }
            paint(force: true);
          }
        },
      );
    } finally {
      open?.done = true;
      _core = null;
      core.close();
    }
    final settled = dedupeTail(live.text);
    if (settled != live.text) {
      live.text = settled;
      if (mounted) setState(() {});
    }
  }

  /// 服务端问「要不要动这一下」：用同一套底栏弹层，问完把话带回内核。
  Future<void> _answerAsk(AskPrompt ask, bool allow) async {
    if (!ask.pending) return;
    setState(() => ask.status = allow ? 'allowed' : 'denied');
    final core = CoreChat(baseUrl: kBaseUrl, token: kPanelKey);
    try {
      await core.approve(ask.id, allow);
    } catch (_) {
      if (mounted) {
        setState(() => ask.status = 'pending');
        _toast('没送出去，再点一次');
      }
    } finally {
      core.close();
    }
  }


  /// 确认的话也留一行在过程里，回头知道自己当时怎么答的。
  void live_note(String text) {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _persist({bool bump = true}) async {
    final store = _store;
    if (store == null) return;
    try {
      store.writeChat(_sessionId, [
        for (final b in _bubbles)
          if (b.text.isNotEmpty ||
              b.steps.isNotEmpty ||
              b.cards.isNotEmpty ||
              b.image != null)
            {
            'me': b.me,
            'text': b.text,
            'at': b.at?.toIso8601String() ?? '',
            if (b.image != null) 'image': base64Encode(b.image!),
            if (b.steps.isNotEmpty)
              'steps': [
                for (final st in b.steps)
                  {'label': st.label, 'done': st.done, 'bad': st.bad},
              ],
          },
      ]);
      final cards = <int, List<Map<String, dynamic>>>{};
      for (var i = 0; i < _bubbles.length; i++) {
        final list = _bubbles[i].cards;
        if (list.isEmpty) continue;
        cards[i] = [for (final c in list) c.toJson()];
      }
      store.writeCards(_sessionId, cards);
      if (bump) _touchSession(countDelta: 1);
    } catch (_) {}
  }

  /// 更新当前会话在列表里的样子：标题、时间、句数。
  void _touchSession({String? title, int countDelta = 0}) {
    final store = _store;
    final i = _sessions.indexWhere((s) => s.id == _sessionId);
    if (i < 0) return;
    final cur = _sessions[i];
    final next = ChatSession(
      id: cur.id,
      title: (cur.title.isEmpty || cur.title == '新对话') && title != null
          ? title
          : cur.title,
      updated: DateTime.now().millisecondsSinceEpoch,
      profile: _profileKey,
      model: _model,
      count: cur.count + countDelta,
    );
    _sessions = List<ChatSession>.from(_sessions)..[i] = next;
    store?.save(_sessions, current: _sessionId);
  }

  Future<void> _newSession({bool silent = false}) async {
    final store = _store;
    if (store == null) return;
    final id = SessionStore.newId();
    final fresh = ChatSession(
      id: id,
      title: '新对话',
      updated: DateTime.now().millisecondsSinceEpoch,
      profile: _profileKey,
      model: _defaultModel,
    );
    _sessions = [fresh, ..._sessions];
    _sessionId = id;
    store.save(_sessions, current: id);
    setState(() {
      _bubbles = [];
      _plain = [];
      _digest = '';
      _agent = null;
    });
    await _loadSession(id);
    _toBottom(force: true);
    if (!silent) _toast('开了个新对话');
  }

  Future<void> _openSession(String id) async {
    if (id == _sessionId || _busy) return;
    final saved = _session;
    if (saved != null) await _persist(bump: false);
    final target = _sessions.firstWhere(
      (s) => s.id == id,
      orElse: () =>
          ChatSession(id: id, title: '', updated: 0, profile: _profileKey),
    );
    setState(() {
      _sessionId = id;
      _profileKey = _profiles.any((p) => p.key == target.profile)
          ? target.profile
          : _profiles.first.key;
      _model = _modelFor(id);
    });
    _store?.save(_sessions, current: id);
    await _loadSession(id);
    _toBottom(force: true);
  }

  Future<void> _deleteSession(String id) async {
    final store = _store;
    if (store == null || _busy) return;
    final yes = await showConduitDialog<bool>(
      context,
      title: '删掉这个对话？',
      content: (_) => const Text('只删这台手机上的这一串聊天，别的对话、便笺和报告都不动。'),
      actions: (ctx) => [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('算了'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('删掉'),
        ),
      ],
    );
    if (!mounted || yes != true) return;
    store.delete(id);
    final rest = _sessions.where((s) => s.id != id).toList();
    setState(() => _sessions = rest);
    if (id == _sessionId) {
      if (rest.isEmpty) {
        await _newSession(silent: true);
      } else {
        _sessionId = rest.first.id;
        setState(() {
          _profileKey = _profiles.any((p) => p.key == rest.first.profile)
              ? rest.first.profile
              : _profiles.first.key;
        });
        store.save(_sessions, current: _sessionId);
        await _loadSession(_sessionId);
        _toBottom(force: true);
      }
    } else {
      store.save(_sessions, current: _sessionId);
    }
  }

  /// 视图扩展里改完状态后重画一次（extension 不是 State 子类，碰不到 setState）。
  void repaint() => setState(() {});

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: sansStyle(Tokens.of(context), size: 12.5)),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) => _buildConduit(context);

  /// 一个十几字节的小文件，同步读；异步读会在启动时多挂一拍，测试里也不好等。
  /// 存的可能是旧格式（没有供应商前缀），`_boot` 里会再比一遍清单。
  String _loadModel(String dir, List<AgentModel> models) {
    try {
      final saved = File('$dir/model.txt').readAsStringSync().trim();
      if (models.any((m) => m.id == saved)) return saved;
      // 老版本存的 `gpt-5.6-sol`，补上工作档前缀试试
      final upgraded = 'work/$saved';
      if (saved.isNotEmpty && models.any((m) => m.id == upgraded))
        return upgraded;
    } catch (_) {
      // 第一次打开没有这个文件，用默认的。
    }
    return kDefaultAgentModel;
  }

  void _saveModel(String dir, String model) {
    try {
      Directory(dir).createSync(recursive: true);
      File('$dir/model.txt').writeAsStringSync(model);
    } catch (_) {
      // 存不下就这次先用着，下次启动回默认，不值得打断聊天。
    }
  }

  Future<void> _pickModel() async {
    final rows = _toolModels;
    final picked = await showConduitSheet<String>(
      context,
      builder: (ctx) {
        final s = ConduitSkin.of(ctx);
        // 按厂商分组，组内保持服务端给的顺序。
        final groups = <String, List<AgentModel>>{};
        for (final m in rows) {
          groups.putIfAbsent(m.vendor, () => <AgentModel>[]).add(m);
        }
        return ListView(
          primary: false,
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
              child: Text('用哪个模型', style: s.heading(ctx)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Text(
                '工具在手机上跑，换哪家都能翻手帐。选完记在手机里，下一串对话也用它。',
                style: s.detail(ctx),
              ),
            ),
            for (final group in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
                child: Text(group.key, style: s.detail(ctx)),
              ),
              for (final m in group.value)
                ConduitOption(
                  label: m.label.isEmpty ? m.id : m.label,
                  detail: [
                    if (m.note.isNotEmpty) m.note,
                    if (m.id == _defaultModel) '默认',
                  ].join(' · '),
                  selected: m.id == _model,
                  unavailableLabel: m.ready ? null : m.blockedLabel,
                  onTap: m.ready ? () => Navigator.of(ctx).pop(m.id) : null,
                ),
            ],
          ],
        );
      },
    );
    if (!mounted || picked == null || picked == _model) return;
    setState(() {
      _model = picked;
      _defaultModel = picked;
    });
    // 模型是这串对话的属性：写回索引，重开时还认得。
    final i = _sessions.indexWhere((s) => s.id == _sessionId);
    if (i >= 0) {
      final cur = _sessions[i];
      _sessions = List<ChatSession>.from(_sessions)
        ..[i] = ChatSession(
          id: cur.id,
          title: cur.title,
          updated: cur.updated,
          profile: cur.profile,
          model: picked,
          count: cur.count,
        );
      _store?.save(_sessions, current: _sessionId);
    }
    final dir = _agentDir;
    if (dir != null) _saveModel(dir, picked);
  }

  /// 对话列表从左边滑出来（跟电脑上同一套手感：三条杠或左缘右滑拉出）。
  Future<void> _openSessions() async {
    _scaffoldKey.currentState?.openDrawer();
  }


}
