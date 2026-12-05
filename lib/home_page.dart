import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'agent/agent_page.dart';
import 'api.dart';
import 'app_dock.dart';
import 'engineer/client.dart';
import 'engineer/workbench.dart';
import 'hana_bento.dart';
import 'hana_data.dart';
import 'hana_search.dart';
import 'notes_page.dart';
import 'panels.dart';
import 'reports_page.dart';
import 'settings_page.dart';
import 'share_bridge.dart';
import 'share_sheet.dart';
import 'stock_page.dart';
import 'stock_service.dart';
import 'theme.dart';
import 'todo_client.dart';
import 'tools_page.dart';
import 'vault_page.dart';
import 'viewer_page.dart';
import 'web_kit.dart';

/// Native five-tab shell, plus the assistant entry on the dock.
/// Only the panel tab uses Hana Soft Bento.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.api,
    this.hanaApi,
    this.todos,
    this.glassReady = true,
  });

  final HandApi? api;
  final HanaApi? hanaApi;
  final TodoClient? todos;
  final bool glassReady;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  late final _api = widget.api ?? HandApi();
  late final _hanaApi = widget.hanaApi ?? HanaApi();
  late final _todoApi =
      widget.todos ?? TodoClient(baseUrl: kBaseUrl, token: kPanelKey);
  final _scroll = ScrollController();
  final _panelStorage = PageStorageBucket();
  HandData? _data;
  ToolStats? _stats;
  HanaProjects? _projects;
  HanaStock? _stock;
  HanaEngineer? _engineer;
  HanaPhotos? _photos;
  HanaPhotography? _photography;
  TodoSummary? _todo;
  String? _error;
  bool _loading = true;
  bool _shareShowing = false;
  bool _clipScanning = false;
  int _tab = 0;
  int _generation = 0;
  int _vaultShareRevision = 0;
  NoteHit? _noteHit;

  List<PanelCard> get _cards =>
      buildPanelCards(_data ?? const HandData(groups: [], hiddenCount: 0));

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    ShareInbox.pending.addListener(_onSharedIn);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_maybeOpenShare());
      // 冷启动也可能是「在小红书复制了链接再点开小花手帐」。
      unawaited(_scanClipboard(const Duration(milliseconds: 700)));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // 从 B站/小红书复制完切回来：等窗口拿到焦点再读剪贴板（Android 10+ 的限制）。
    unawaited(_scanClipboard(const Duration(milliseconds: 600)));
    // 她在小助手里记了待办，回到首页就该看见。
    _refreshTodos();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ShareInbox.pending.removeListener(_onSharedIn);
    _scroll.dispose();
    if (widget.hanaApi == null) _hanaApi.close();
    if (widget.todos == null) _todoApi.close();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.fetch();
      if (!mounted || generation != _generation) return;
      final names = _cardsFor(data);
      setState(() {
        _data = data;
        _loading = false;
      });
      // Only load feeds for actual panel entries. They update independently and
      // do not delay rendering the report index or its pull-to-refresh feedback.
      _facet(generation, _api.fetchToolStats(), (value) => _stats = value);
      _facet(generation, _todoApi.fetch(), (value) {
        if (value != null) _todo = value;
      });
      _facet(generation, _hanaApi.projects(), (value) => _projects = value);
      if (names.contains('股票面板')) {
        _facet(generation, _hanaApi.stock(), (value) => _stock = value);
      }
      if (names.contains('工程师面板')) {
        _facet(generation, _hanaApi.engineer(), (value) => _engineer = value);
      }
      if (names.contains('照片墙')) {
        _facet(generation, _hanaApi.photos(), (value) => _photos = value);
      }
      if (names.contains('摄影笔记')) {
        _facet(
          generation,
          _hanaApi.photography(),
          (value) => _photography = value,
        );
      }
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = _friendly(error);
        _loading = false;
      });
    }
  }

  /// 待办单独刷新：不重拉整套首页，失败也不动已有的那几行。
  void _refreshTodos() {
    final generation = _generation;
    _facet(generation, _todoApi.fetch(), (value) {
      if (value != null) _todo = value;
    });
  }

  Set<String> _cardsFor(HandData data) =>
      buildPanelCards(data).map((card) => card.name).toSet();

  void _facet<T>(int generation, Future<T> request, ValueChanged<T> apply) {
    unawaited(
      request.then((value) {
        if (mounted && generation == _generation) setState(() => apply(value));
      }),
    );
  }

  String _friendly(Object error) {
    final message = error.toString();
    if (message.contains('SocketException') || message.contains('Handshake')) {
      return '请检查手机是否连着手帐服务所在的网络。';
    }
    if (message.contains('TimeoutException')) return '等太久了，网络可能有点慢。';
    return message;
  }

  void _openCard(PanelCard card) {
    final item = card.item;
    if (card.name == '工程师面板') {
      _openEngineer();
      return;
    }
    if (card.name == '股票面板' && item != null) {
      final navigator = Navigator.of(context);
      HapticFeedback.selectionClick();
      final stockService = StockService();
      unawaited(
        navigator
            .push<void>(
              MaterialPageRoute(
                builder: (_) => StockPage(
                  load: () => _hanaApi.stockSnapshot(),
                  loadThs: () => _hanaApi.stockSnapshot(refreshThs: true),
                  service: stockService,
                  openTools: () => navigator.push(
                    MaterialPageRoute(
                      builder: (_) => ViewerPage(
                        title: item.title,
                        url: HandApi.urlFor(item.path),
                      ),
                    ),
                  ),
                ),
              ),
            )
            .whenComplete(stockService.close),
      );
      return;
    }
    final view = card.view;
    if (view != null) {
      _openTool(card.name, appViewUrl(view));
    } else if (item != null) {
      _openTool(item.title, HandApi.urlFor(item.path));
    }
  }

  void _openEngineer() {
    final navigator = Navigator.of(context);
    final client = EngineerClient();
    HapticFeedback.selectionClick();
    navigator.push<void>(
      MaterialPageRoute(
        builder: (_) => EngineerWorkbench(
          client: client,
          openOriginal: (title, path) => navigator.push<void>(
            MaterialPageRoute(
              builder: (_) =>
                  ViewerPage(title: title, url: client.url(path).toString()),
            ),
          ),
          sendPrompt: (title, prompt) => navigator.push<void>(
            MaterialPageRoute(
              builder: (_) =>
                  AgentPage(initialTitle: title, initialPrompt: prompt),
            ),
          ),
        ),
      ),
    );
  }

  void _openTool(String title, String url) {
    if (title == '报告') {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const ReportsPage()));
      return;
    }
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ViewerPage(
              title: title,
              url: url,
              current: _tab,
              onPick: _go,
              onAssistant: _assistant,
            ),
      ),
    );
  }

  void _go(int i, {NoteHit? note}) {
    if (i == _tab) return;
    HapticFeedback.selectionClick();
    setState(() {
      _tab = i;
      _noteHit = note;
    });
  }

  void _onSharedIn() => _maybeOpenShare();

  /// 看一眼剪贴板里有没有刚复制的链接（B站、小红书、公众号都算），
  /// 有就当成一次分享递给同一张面板；没有就什么都不做。
  Future<void> _scanClipboard(Duration wait) async {
    if (_clipScanning) return;
    _clipScanning = true;
    try {
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      if (!mounted || _shareShowing) return;
      final share = await ClipboardInbox.scan();
      if (!mounted || share == null || _shareShowing) return;
      ShareInbox.offer(share);
    } catch (_) {
      // 剪贴板读不到就算了，别拿这个打扰她。
    } finally {
      _clipScanning = false;
    }
  }

  Future<void> _maybeOpenShare() async {
    if (!mounted || _shareShowing) return;
    final share = ShareInbox.pending.value;
    if (share == null) return;
    _shareShowing = true;
    final saved = await showShareSheet(context, share);
    _shareShowing = false;
    ShareInbox.consume(share);
    if (!mounted) return;
    // Keep her current tab and vault filters; reload the native vault in place.
    if (saved && _tab == 2) setState(() => _vaultShareRevision++);
    if (ShareInbox.pending.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeOpenShare());
    }
  }

  void _assistant() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const AgentPage(pollInbox: true)));
    // 聊完回来她可能刚记/划掉了一条待办。
    if (mounted) _refreshTodos();
  }

  /// 点开待办卡：先摊开看全部，再看她要不要让小助手来排。
  Future<void> _openTodos() async {
    final plan = await TodoSheet.show(context, _todo);
    if (!mounted || plan != true) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            const AgentPage(initialPrompt: '帮我看看待办，今天先做哪一件？', pollInbox: true),
      ),
    );
    if (mounted) _refreshTodos();
  }

  Future<void> _menu() async {
    final skin = HanaSkin.of(context);
    final card = await showModalBottomSheet<PanelCard>(
      context: context,
      backgroundColor: skin.chrome.card,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('全部面板')),
            for (final card in _cards)
              ListTile(
                leading: const Icon(Icons.dashboard_outlined),
                title: Text(card.name),
                subtitle: Text(card.desc),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).pop(card),
              ),
          ],
        ),
      ),
    );
    if (mounted && card != null) _openCard(card);
  }

  Future<void> _search() async {
    final hit = await Navigator.of(context).push<HanaSearchHit>(
      MaterialPageRoute(
        builder: (_) =>
            HanaSearchPage(api: _hanaApi, reports: _data?.all ?? const []),
      ),
    );
    if (!mounted || hit == null) return;
    final noteId = hit.noteId;
    if (noteId != null) {
      _go(
        1,
        note: NoteHit(
          id: noteId,
          title: hit.title,
          date: hit.date,
          snippet: hit.detail,
        ),
      );
    } else if (hit.path.startsWith('reports/项目面板/')) {
      _openTool('项目面板', appViewUrl('projects'));
    } else {
      _openTool(hit.title, HandApi.urlFor(hit.path));
    }
  }

  Widget _body(HomeSkin skin, {double dockClearance = 0}) => switch (_tab) {
    1 => NotesPage(initialHit: _noteHit, dockClearance: dockClearance),
    2 => VaultPage(
      refreshRevision: _vaultShareRevision,
      dockClearance: dockClearance,
    ),
    3 => ToolsPage(
      skin: skin,
      data: _data,
      stats: _stats,
      onOpen: _openTool,
      dockClearance: dockClearance,
    ),
    4 => SettingsPage(skin: skin, dockClearance: dockClearance),
    _ => PageStorage(
      bucket: _panelStorage,
      child: HanaBento(
        controller: _scroll,
        dockClearance: dockClearance,
        cards: _cards,
        loading: _loading,
        error: _error,
        projects: _projects,
        stock: _stock,
        engineer: _engineer,
        photos: _photos,
        photography: _photography,
        todo: _todo,
        onTodos: _openTodos,
        onRefresh: _load,
        onOpen: _openCard,
        onMenu: _menu,
        onSearch: _search,
      ),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final skin = HomeSkin.of(context);
    final dockSkin = HanaSkin.of(context).chrome;
    // Read keyboard insets before Scaffold consumes them.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_tab != 0) {
          setState(() {
            _tab = 0;
            _noteHit = null;
          });
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: _tab == 0 ? dockSkin.desk : skin.desk,
        // The native lists draw behind the same dock; Scaffold keeps transient
        // actions (e.g. a floating SnackBar) above it.
        extendBody: true,
        body: _body(
          skin,
          dockClearance: typing ? 0 : AppDock.floatingClearance(context),
        ),
        bottomNavigationBar: typing
            ? null
            : AppDock(
                key: const ValueKey('hana-liquid-dock'),
                skin: dockSkin,
                current: _tab,
                onPick: _go,
                onAssistant: _assistant,
                hana: true,
                liquidGlass: true,
                glassReady: widget.glassReady,
              ),
      ),
    );
  }
}
