import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'stock_service.dart';

class StockToolsPage extends StatefulWidget {
  const StockToolsPage({
    super.key,
    required this.service,
    required this.openLegacy,
    this.initialCode,
    this.initialName,
  });

  final StockService service;
  final VoidCallback openLegacy;
  final String? initialCode, initialName;

  @override
  State<StockToolsPage> createState() => _StockToolsPageState();
}

class _StockToolsPageState extends State<StockToolsPage> {
  late final TextEditingController _ratingCode;
  late final TextEditingController _ratingName;
  late final TextEditingController _gridCode;
  Timer? _gridPoll;
  StockGridStatus? _grid;
  List<StockQueueEntry>? _queue;
  StockHoldingsPreview? _preview;
  String? _gridError, _queueError, _ocrError;
  (String, bool)? _gridFeedback, _ratingFeedback;
  bool _gridLoading = false, _queueLoading = false, _bulkLoading = false;
  bool _saving = false, _ocrBusy = false;

  @override
  void initState() {
    super.initState();
    final code = widget.initialCode ?? '';
    _ratingCode = TextEditingController(text: code);
    _ratingName = TextEditingController(text: widget.initialName ?? '');
    _gridCode = TextEditingController(text: code);
    unawaited(_loadGrid());
    unawaited(_loadQueue());
  }

  @override
  void dispose() {
    _gridPoll?.cancel();
    _ratingCode.dispose();
    _ratingName.dispose();
    _gridCode.dispose();
    super.dispose();
  }

  static String _message(Object error) =>
      error is StockServiceException ? error.message : '操作未能完成，请检查连接后刷新状态';

  Future<void> _loadGrid() async {
    if (!mounted || _gridLoading) return;
    _gridPoll?.cancel();
    setState(() => _gridLoading = true);
    try {
      final status = await widget.service.gridStatus();
      if (!mounted) return;
      setState(() {
        _grid = status;
        _gridError = null;
      });
      if (status.running) {
        _gridPoll = Timer(const Duration(seconds: 2), () {
          unawaited(_loadGrid()); // Status only. Never repeats a POST.
        });
      }
    } catch (error) {
      if (mounted) setState(() => _gridError = _message(error));
    } finally {
      if (mounted) setState(() => _gridLoading = false);
    }
  }

  Future<void> _loadQueue() async {
    if (!mounted || _queueLoading) return;
    setState(() => _queueLoading = true);
    try {
      final queue = await widget.service.ratingQueue();
      if (!mounted) return;
      setState(() {
        _queue = queue;
        _queueError = null;
      });
    } catch (error) {
      if (mounted) setState(() => _queueError = _message(error));
    } finally {
      if (mounted) setState(() => _queueLoading = false);
    }
  }

  Future<bool> _confirm({
    required String title,
    required String details,
    required String button,
    List<String> items = const [],
  }) async {
    FocusScope.of(context).unfocus();
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => Theme(
            data: _theme(dialogContext),
            child: AlertDialog(
              scrollable: true,
              title: Text(title),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(details),
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(item),
                    ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: Text(button),
                ),
              ],
            ),
          ),
        ) ??
        false;
  }

  Future<void> _submit({
    required Future<void> Function() action,
    required Future<void> Function() refresh,
    required String note,
    bool grid = false,
  }) async {
    if (!mounted || _saving) return;
    void feedback((String, bool)? message) {
      if (grid) {
        _gridFeedback = message;
      } else {
        _ratingFeedback = message;
      }
    }

    setState(() {
      _saving = true;
      feedback(null);
    });
    try {
      await action();
      if (mounted) setState(() => feedback((note, false)));
    } catch (error) {
      if (mounted) setState(() => feedback((_message(error), true)));
    } finally {
      if (mounted) {
        await refresh(); // Reconcile unknown replies with a safe GET.
        if (mounted) setState(() => _saving = false);
      }
    }
  }

  Future<void> _askRating(StockTarget target) async {
    if (_saving || _bulkLoading) return;
    if (!StockService.isValidCode(target.code)) {
      setState(() => _ratingFeedback = ('请输入 6 位股票代码', true));
      return;
    }
    final approved = await _confirm(
      title: '重新排队评级？',
      details: '将 ${target.label} 加入待评队列。重复请求会增加排队次数，评级仍由 Hanako 执行。',
      button: '确认排队',
    );
    if (!approved || !mounted) return;
    await _submit(
      action: () => widget.service.requestRating(target.code, target.name),
      refresh: _loadQueue,
      note: '${target.label} 已提交队列，等待 Hanako 评级。',
    );
  }

  Future<void> _askBatchRating() async {
    if (_saving || _bulkLoading) return;
    setState(() {
      _bulkLoading = true;
      _ratingFeedback = null;
    });
    try {
      final targets = await widget.service.staleRatings();
      if (!mounted) return;
      if (targets.isEmpty) {
        setState(() => _ratingFeedback = ('当前没有待重评的股票。', false));
        return;
      }
      final approved = await _confirm(
        title: '排队 ${targets.length} 只待重评股票？',
        details: '只提交下面这份名单，已在队列中的股票会增加请求次数。评级仍由 Hanako 执行。',
        items: targets.map((target) => target.label).toList(growable: false),
        button: '确认批量排队',
      );
      if (!approved || !mounted) return;
      await _submit(
        action: () => widget.service.requestRatings(targets),
        refresh: _loadQueue,
        note: '已提交 ${targets.length} 只股票，等待 Hanako 评级。',
      );
    } catch (error) {
      if (mounted) setState(() => _ratingFeedback = (_message(error), true));
    } finally {
      if (mounted) setState(() => _bulkLoading = false);
    }
  }

  Future<void> _askGrid({required bool all}) async {
    final status = _grid;
    if (_saving ||
        _gridLoading ||
        _gridError != null ||
        status == null ||
        status.running) {
      return;
    }
    final code = _gridCode.text.trim();
    if (!all && !status.allCodes.contains(code)) {
      setState(() => _gridFeedback = ('请输入可重算名单内的 6 位股票代码', true));
      return;
    }
    final approved = await _confirm(
      title: all ? '重算全部网格？' : '重算 $code 的网格？',
      details: all
          ? '将按原服务的范围重算持仓与关注池里的可用股票，不含基金和 ETF。当前有 ${status.allCodes.length} 只。'
          : '仅重算 $code，不会启动全量重算。',
      button: all ? '确认全量重算' : '确认单只重算',
    );
    if (!approved || !mounted) return;
    await _submit(
      action: all
          ? widget.service.recalcAll
          : () => widget.service.recalcStock(code),
      refresh: _loadGrid,
      grid: true,
      note: all ? '已启动全量网格重算。' : '已启动 $code 的网格重算。',
    );
  }

  Future<void> _readScreenshot() async {
    if (_ocrBusy) return;
    setState(() {
      _ocrBusy = true;
      _ocrError = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (!mounted || file == null) return;
      if (await file.length() > StockService.maxScreenshotBytes) {
        throw const StockServiceException('请选择 12 MB 以内的截图');
      }
      if (!mounted) return;
      final approved = await _confirm(
        title: '识别这张持仓截图？',
        details: '「${file.name}」会发送到手帐服务识别。截图可能含账户信息；这里仅预览，不修改持仓。',
        button: '发送并预览',
      );
      if (!approved || !mounted) return;
      setState(() => _preview = null);
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final preview = await widget.service.previewHoldings(bytes);
      if (mounted) setState(() => _preview = preview);
    } catch (error) {
      if (mounted) {
        setState(
          () => _ocrError = error is PlatformException
              ? '无法读取相册，请检查权限，或使用原股票网页。'
              : _message(error),
        );
      }
    } finally {
      if (mounted) setState(() => _ocrBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = _theme(context);
    final palette = _ToolsPalette(theme.brightness);
    return Theme(
      data: theme,
      child: Scaffold(
        backgroundColor: palette.bg,
        appBar: AppBar(title: const Text('我的'), backgroundColor: palette.bg),
        body: Builder(
          builder: (context) => SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    _card(palette, [
                      _sectionTitle(context, '股票工具', large: true),
                      const SizedBox(height: 12),
                      _ocrSection(context, palette),
                      _divider(palette),
                      _gridSection(context, palette),
                      _divider(palette),
                      _queueSection(context, palette),
                    ]),
                    const SizedBox(height: 12),
                    _card(palette, [
                      _sectionTitle(context, '显示与兼容', large: true),
                      const SizedBox(height: 8),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.language_outlined),
                        title: const Text('原股票网页'),
                        subtitle: const Text('保留旧版入口'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: widget.openLegacy,
                      ),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _ocrSection(BuildContext context, _ToolsPalette palette) {
    final preview = _preview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context, '导入持仓'),
        _caption(context, palette, '从相册选择持仓截图，核对识别结果。此处不会写入持仓。'),
        _buttons([
          OutlinedButton.icon(
            onPressed: _ocrBusy ? null : _readScreenshot,
            icon: const Icon(Icons.image_outlined),
            label: Text(_ocrBusy ? '正在处理截图…' : '选截图预览'),
          ),
          if (preview != null && !_ocrBusy)
            TextButton(
              onPressed: () => setState(() => _preview = null),
              child: const Text('清除预览'),
            ),
        ]),
        if (_ocrError != null) _note(context, palette, _ocrError!, alert: true),
        if (preview != null) ...[
          _note(
            context,
            palette,
            preview.compared
                ? '识别 ${preview.rows.length} 项 · ${preview.missing.length} 项现有持仓未出现在截图中'
                : '识别 ${preview.rows.length} 项 · 暂未完成与现有持仓的比对',
          ),
          for (final warning in preview.warnings)
            _caption(context, palette, warning),
          for (final row in preview.rows)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${row.label}${switch (row.kind) {
                      'new' => ' · 新出现',
                      'changed' => ' · 有变动',
                      'same' => ' · 一致',
                      _ => '',
                    }}',
                  ),
                  _caption(
                    context,
                    palette,
                    '股数 ${row.shares ?? '—'} · 成本 ${row.cost ?? '—'}',
                  ),
                  for (final change in row.changes)
                    _caption(context, palette, change),
                ],
              ),
            ),
          if (preview.missing.isNotEmpty)
            _caption(
              context,
              palette,
              '未出现在截图中（未修改）：${preview.missing.map((row) => row.label).join('、')}',
            ),
        ],
      ],
    );
  }

  Widget _gridSection(BuildContext context, _ToolsPalette palette) {
    final grid = _grid;
    final feedback = _gridFeedback;
    final canStart =
        !_saving &&
        !_gridLoading &&
        _gridError == null &&
        grid != null &&
        !grid.running &&
        grid.allCodes.isNotEmpty;
    String label = '正在读取任务状态…';
    if (grid != null) {
      final scope = grid.label.isEmpty ? '网格' : grid.label;
      label = grid.running
          ? '运行中 · $scope · 已用 ${grid.elapsed.round()} 秒'
          : switch (grid.ok) {
              true => '上次重算完成 · $scope · 成功 ${grid.done} 只',
              false => '上次重算失败 · $scope · 成功 ${grid.done} 只',
              null => '暂无重算任务',
            };
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context, '网格刷新'),
        _caption(context, palette, '确认后调用原重算接口，不改网格算法。'),
        const SizedBox(height: 8),
        _note(
          context,
          palette,
          _gridError ?? label,
          alert: _gridError != null || grid?.ok == false,
        ),
        if (grid != null)
          _caption(
            context,
            palette,
            '可重算 ${grid.allCodes.length} 只 · 不含基金和 ETF',
          ),
        _buttons([
          TextButton.icon(
            onPressed: _gridLoading || _saving ? null : _loadGrid,
            icon: const Icon(Icons.refresh),
            label: Text(_gridLoading ? '正在读取…' : '刷新状态'),
          ),
        ]),
        _codeField(_gridCode, '要重算的股票代码'),
        _buttons([
          OutlinedButton(
            onPressed: canStart ? () => _askGrid(all: false) : null,
            child: const Text('重算单只'),
          ),
          OutlinedButton(
            onPressed: canStart ? () => _askGrid(all: true) : null,
            child: const Text('重算全部'),
          ),
        ]),
        if (feedback != null)
          _note(context, palette, feedback.$1, alert: feedback.$2),
      ],
    );
  }

  Widget _queueSection(BuildContext context, _ToolsPalette palette) {
    final queue = _queue;
    final feedback = _ratingFeedback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context, '紫苏叶评级队列'),
        _caption(context, palette, '评级仍由 Hanako 执行。队列表示待处理，不代表评级已经完成。'),
        const SizedBox(height: 8),
        _note(
          context,
          palette,
          _queueError ??
              (queue == null
                  ? '正在读取评级队列…'
                  : queue.isEmpty
                  ? '当前没有排队的股票'
                  : '${queue.length} 只等待评级'),
          alert: _queueError != null,
        ),
        for (final entry in queue ?? const <StockQueueEntry>[])
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(entry.label),
            subtitle: Text(
              [
                if (entry.requestedAt != null) entry.requestedAt!,
                if (entry.times != null) '请求 ${entry.times} 次',
              ].join(' · '),
            ),
            trailing: IconButton(
              tooltip: '重新排队 ${entry.label}',
              onPressed: _saving || _bulkLoading
                  ? null
                  : () => _askRating(entry),
              icon: const Icon(Icons.replay),
            ),
          ),
        _buttons([
          TextButton.icon(
            onPressed: _queueLoading || _saving ? null : _loadQueue,
            icon: const Icon(Icons.refresh),
            label: Text(_queueLoading ? '正在读取…' : '刷新队列'),
          ),
        ]),
        _codeField(
          _ratingCode,
          '要重评的股票代码',
          onChanged: (_) => _ratingName.clear(),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _ratingName,
          decoration: const InputDecoration(labelText: '股票简称（选填）'),
          inputFormatters: [LengthLimitingTextInputFormatter(40)],
        ),
        _buttons([
          OutlinedButton(
            onPressed: _saving || _bulkLoading
                ? null
                : () => _askRating(
                    StockTarget(
                      _ratingCode.text.trim(),
                      _ratingName.text.trim(),
                    ),
                  ),
            child: const Text('排队单只'),
          ),
          OutlinedButton(
            onPressed: _saving || _bulkLoading ? null : _askBatchRating,
            child: Text(_bulkLoading ? '正在读取名单…' : '批量排队待重评'),
          ),
        ]),
        if (feedback != null)
          _note(context, palette, feedback.$1, alert: feedback.$2),
      ],
    );
  }

  Widget _codeField(
    TextEditingController controller,
    String label, {
    ValueChanged<String>? onChanged,
  }) => TextField(
    controller: controller,
    onChanged: onChanged,
    decoration: InputDecoration(labelText: label),
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ],
  );

  Widget _buttons(List<Widget> children) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Wrap(spacing: 8, runSpacing: 4, children: children),
  );

  Widget _card(_ToolsPalette palette, List<Widget> children) => Container(
    decoration: BoxDecoration(
      color: palette.paper,
      border: Border.all(color: palette.line),
      borderRadius: BorderRadius.circular(16),
    ),
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );

  Widget _divider(_ToolsPalette palette) =>
      Divider(height: 24, color: palette.line);

  Widget _sectionTitle(
    BuildContext context,
    String title, {
    bool large = false,
  }) => Text(
    title,
    style:
        (large
                ? Theme.of(context).textTheme.titleLarge
                : Theme.of(context).textTheme.titleMedium)
            ?.copyWith(fontWeight: FontWeight.w700),
  );

  Widget _caption(BuildContext context, _ToolsPalette palette, String text) =>
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: palette.sub, height: 1.5),
        ),
      );

  Widget _note(
    BuildContext context,
    _ToolsPalette palette,
    String text, {
    bool alert = false,
  }) => Semantics(
    liveRegion: true,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: alert ? palette.amber : palette.sage,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5),
      ),
    ),
  );

  ThemeData _theme(BuildContext context) {
    final base = Theme.of(context);
    final p = _ToolsPalette(base.brightness);
    final scheme = base.colorScheme.copyWith(
      primary: p.accent,
      onPrimary: p.dark ? p.bg : Colors.white,
      surface: p.paper,
      onSurface: p.ink,
      onSurfaceVariant: p.sub,
      outline: p.sub,
      outlineVariant: p.line,
    );
    return base.copyWith(
      colorScheme: scheme,
      textTheme: base.textTheme.apply(bodyColor: p.ink, displayColor: p.ink),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        isDense: true,
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 44)),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
      ),
    );
  }
}

/// Colors from the tools mockup's warm paper / lilac / sage palette.
class _ToolsPalette {
  _ToolsPalette(Brightness brightness) : dark = brightness == Brightness.dark;

  final bool dark;
  Color get bg => dark ? const Color(0xff211e26) : const Color(0xfffaf8f5);
  Color get paper => dark ? const Color(0xff2c2832) : Colors.white;
  Color get sage => dark ? const Color(0xff303d34) : const Color(0xffeef3ec);
  Color get ink => dark ? const Color(0xfff7f1fa) : const Color(0xff302b40);
  Color get sub => dark ? const Color(0xffc2b9ca) : const Color(0xff645f6e);
  Color get accent => dark ? const Color(0xffd6b8f3) : const Color(0xff6f588e);
  Color get amber => dark ? const Color(0xff443420) : const Color(0xfffff0da);
  Color get line => dark ? const Color(0xff47424e) : const Color(0xffe9e4e8);
}
