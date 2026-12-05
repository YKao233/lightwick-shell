import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:webview_flutter/webview_flutter.dart';

import 'stock_snapshot.dart';
import 'stock_service.dart';
import 'stock_tools.dart';

part 'stock_detail_page.dart';

class StockPage extends StatefulWidget {
  const StockPage({
    super.key,
    required this.load,
    required this.openTools,
    this.loadThs,
    this.service,
    this.initialTab = 0,
    this.standalone = false,
  });

  final Future<StockSnapshot> Function() load;
  final Future<StockSnapshot> Function()? loadThs;
  final VoidCallback openTools;
  final StockService? service;

  /// 0 总览 / 1 我的持仓 / 2 买卖单 / 3 我的
  final int initialTab;

  /// true = 从总览推进来的二级页：没有底栏，标题用二级页标题。
  final bool standalone;

  @override
  State<StockPage> createState() => _StockPageState();
}

class _StockPageState extends State<StockPage> {
  StockSnapshot? _snapshot;
  bool _loading = true, _failed = false, _hideValues = false;
  late int _tab = widget.initialTab;
  StockSide? _filter;
  StockGroup _group = StockGroup.held;
  final Map<StockGroup, StockSort> _sort = {};
  int _request = 0;
  late final AppLifecycleListener _lifecycle;
  Timer? _poll;

  void _scheduleRefresh() {
    _poll?.cancel();
    if (_snapshot?.trading != true) return;
    _poll = Timer.periodic(const Duration(seconds: 20), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true &&
          !_loading &&
          _tab != 3) {
        unawaited(_refresh());
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!_loading && ModalRoute.of(context)?.isCurrent == true) {
          unawaited(_refresh());
        }
      },
    );
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool refreshThs = false}) async {
    if (refreshThs && _loading) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final value = await (refreshThs
          ? widget.loadThs ?? widget.load
          : widget.load)();
      if (mounted && request == _request) {
        setState(() => _snapshot = value);
        _scheduleRefresh();
      }
    } catch (_) {
      if (mounted && request == _request) setState(() => _failed = true);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  void _go(int tab) {
    if (_tab == tab) return;
    HapticFeedback.selectionClick();
    if (!widget.standalone && (tab == 1 || tab == 2)) {
      unawaited(
        Navigator.of(context)
            .push<void>(
              MaterialPageRoute(
                builder: (_) => StockPage(
                  load: widget.load,
                  loadThs: widget.loadThs,
                  service: widget.service,
                  openTools: widget.openTools,
                  initialTab: tab,
                  standalone: true,
                ),
              ),
            )
            .then((_) {
              // 二级页可能刷新过行情，回到总览时对一次。
              if (mounted) unawaited(_refresh());
            }),
      );
      return;
    }
    setState(() {
      _tab = tab;
      _filter = null;
    });
  }

  _StockSkin get s =>
      _StockSkin(Theme.of(context).brightness == Brightness.dark);
  TextStyle _style(
    double size, {
    Color? color,
    bool bold = false,
    bool figures = false,
  }) => TextStyle(
    color: color ?? s.ink,
    fontSize: size,
    height: 1.3,
    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
    fontFeatures: figures ? const [FontFeature.tabularFigures()] : null,
  );

  String _money(double? n, {bool signed = false}) =>
      _hideValues ? '••••' : stockMoney(n, signed: signed);
  String _pct(double? n, {bool signed = false}) => _hideValues
      ? '••••'
      : n == null
      ? '—'
      : '${signed && n > 0 ? '+' : ''}${n.toStringAsFixed(1)}%';
  Color _change(double? n) => _hideValues || n == null || n == 0
      ? s.ink
      : n > 0
      ? s.up
      : s.down;

  @override
  Widget build(BuildContext context) {
    final data = _snapshot;
    return Scaffold(
      backgroundColor: s.bg,
      body: SafeArea(
        bottom: widget.standalone,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              children: [
                _header(),
                if (_loading)
                  LinearProgressIndicator(
                    minHeight: 2,
                    color: s.accent,
                    backgroundColor: s.line,
                  ),
                Expanded(
                  child: RefreshIndicator(
                    color: s.accent,
                    onRefresh: _refresh,
                    child: ListView(
                      key: PageStorageKey('stock-tab-$_tab'),
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        if (_tab == 3)
                          _settings()
                        else if (data == null)
                          _initial()
                        else ...[
                          if (_failed)
                            _message(
                              '刷新失败，以下为上次快照。',
                              action: '重试',
                              onTap: _refresh,
                            ),
                          if (_tab == 0) ...[
                            _assets(data),
                            const SizedBox(height: 8),
                            _heat(data.heat),
                            const SizedBox(height: 8),
                            if (_dueNow(data).isNotEmpty) ...[
                              _dueReview(data),
                              const SizedBox(height: 8),
                            ],
                            _shortcut(
                              Icons.notifications_none_rounded,
                              '今日操作提醒',
                              _attention(data),
                              () => _go(2),
                            ),
                            const SizedBox(height: 8),
                            if (data.concentration != null) ...[
                              _concentration(data),
                              const SizedBox(height: 8),
                            ],
                            _holdings(data, overview: true),
                          ],
                          if (_tab == 1) ..._marketList(data),
                          if (_tab == 2) ...[
                            _reminders(data),
                            if (_filter == null ||
                                _filter == StockSide.buy) ...[
                              const SizedBox(height: 8),
                              _buyPlan(data),
                            ],
                          ],
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              data.asOf.isEmpty
                                  ? '行情时间未提供 · 下拉刷新'
                                  : '行情快照 ${data.asOf}（北京时间）',
                              style: _style(12, color: s.sub),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: widget.standalone ? null : _nav(),
    );
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 16, 0),
    child: Row(
      children: [
        BackButton(
          color: s.ink,
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(switch (_tab) {
            1 => '我的持仓',
            2 => '买卖单',
            3 => '我的',
            _ => '投资手帐',
          }, style: _style(22, bold: true)),
        ),
        if (_tab == 0)
          Image.asset(
            'assets/art/hana-dock-puppy.png',
            width: 54,
            height: 46,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
        IconButton(
          tooltip: '股票工具',
          onPressed: _openNativeTools,
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
          icon: Icon(Icons.work_outline, color: s.ink),
        ),
      ],
    ),
  );

  Widget _nav() => DecoratedBox(
    decoration: BoxDecoration(
      color: s.paper,
      border: Border(top: BorderSide(color: s.line)),
    ),
    child: SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Row(
              children: [
                _destination(0, Icons.home_rounded, Icons.home_outlined, '总览'),
                _destination(3, Icons.person, Icons.person_outline, '我的'),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _destination(int tab, IconData active, IconData idle, String label) {
    final selected = _tab == tab;
    final color = selected ? s.accent : s.sub;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          onTap: () => _go(tab),
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(selected ? active : idle, color: color, size: 23),
                Text(
                  label,
                  style: _style(12, color: color, bold: selected),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(List<Widget> children, {Color? color}) => Material(
    color: color ?? s.paper,
    borderRadius: BorderRadius.circular(17),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );

  Widget _initial() => _card([
    Text(_loading ? '正在读取股票快照…' : '暂时读不到股票数据', style: _style(18, bold: true)),
    if (!_loading) ...[
      Text('检查网络后重试，也可打开原股票工具。', style: _style(14, color: s.sub)),
      Wrap(
        spacing: 8,
        children: [
          TextButton(onPressed: _refresh, child: const Text('重试')),
          TextButton(onPressed: widget.openTools, child: const Text('原股票工具')),
        ],
      ),
    ],
  ]);

  Widget _message(
    String text, {
    required String action,
    required VoidCallback onTap,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: _card([
      Row(
        children: [
          Expanded(
            child: Text(text, style: _style(14, color: s.warning)),
          ),
          TextButton(onPressed: onTap, child: Text(action)),
        ],
      ),
    ], color: s.amber),
  );

  Widget _assets(StockSnapshot data) => _card([
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('自有持仓市值（元）', style: _style(14)),
              Text(
                _money(data.marketValue),
                style: _style(25, bold: true, figures: true),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('今日盈亏', style: _style(14)),
              Text(
                _money(data.day, signed: true),
                style: _style(
                  18,
                  bold: true,
                  color: _change(data.day),
                  figures: true,
                ),
              ),
              if (data.dayPct != null && !_hideValues)
                Text(
                  _pct(data.dayPct, signed: true),
                  style: _style(12, color: _change(data.day)),
                ),
            ],
          ),
        ),
      ],
    ),
    Divider(height: 17, color: s.line),
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _metric(
            '累计收益',
            _money(data.accumulated, signed: true),
            color: _change(data.accumulated),
          ),
        ),
        const SizedBox(width: 12),
        if (data.dayPct != null)
          Expanded(
            child: _metric(
              '自有日涨跌',
              _pct(data.dayPct, signed: true),
              color: _change(data.dayPct),
            ),
          ),
      ],
    ),
  ], color: s.sage);

  Widget _metric(String label, String value, {Color? color}) => Wrap(
    spacing: 5,
    runSpacing: 2,
    children: [
      Text(label, style: _style(14)),
      Text(value, style: _style(14, bold: true, figures: true, color: color)),
    ],
  );

  Widget _reminders(StockSnapshot data, {bool overview = false}) {
    final all = data.reminders;
    final visible = all.where((r) => _filter == null || _filter == r.side);
    final attention = all
        .where(
          (r) =>
              r.state == StockReminderState.review ||
              r.state == StockReminderState.noQuote,
        )
        .length;
    return _card([
      Row(
        children: [
          Icon(Icons.notifications_none_rounded, color: s.accent, size: 24),
          const SizedBox(width: 6),
          Expanded(child: Text('今日操作提醒', style: _style(18, bold: true))),
          if (attention > 0)
            Text(
              '$attention 项待关注',
              style: _style(12, color: s.accent, bold: true),
            ),
        ],
      ),
      Text('按已有计划提醒 · 不自动下单', style: _style(12, color: s.sub)),
      const SizedBox(height: 8),
      LayoutBuilder(
        builder: (context, bounds) {
          const gap = 6.0;
          final minChip =
              16 + 46 * MediaQuery.textScalerOf(context).scale(12) / 12;
          final columns = bounds.maxWidth >= minChip * 4 + gap * 3 ? 4 : 2;
          final width = (bounds.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: 4,
            children: [
              SizedBox(width: width, child: _chip(null, '全部', all.length)),
              for (final (side, label) in const [
                (StockSide.buy, '买入'),
                (StockSide.sell, '卖出'),
                (StockSide.watch, '观察'),
              ])
                SizedBox(
                  width: width,
                  child: _chip(
                    side,
                    label,
                    all.where((r) => r.side == side).length,
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 4),
      if (visible.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(
            all.isEmpty ? '暂时没有操作提醒。' : '这个分类暂时没有提醒。',
            style: _style(14, color: s.sub),
          ),
        ),
      for (final r in overview ? visible.take(3) : visible)
        _reminder(
          r,
          overview: overview,
          showCode: visible.where((o) => o.name == r.name).length > 1,
        ),
      if (overview) ...[
        const SizedBox(height: 5),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => _go(2),
            style: FilledButton.styleFrom(
              backgroundColor: s.solid,
              foregroundColor: Colors.white,
              minimumSize: const Size(48, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text('查看今日买卖单 →'),
          ),
        ),
      ] else
        Text('达价只代表快照价格符合条件，请在券商核对行情与数量。', style: _style(12, color: s.sub)),
    ]);
  }

  Widget _chip(StockSide? side, String title, int count) {
    final selected = _filter == side;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => setState(() => _filter = side),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 64),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? s.solid : s.neutral,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Align(
            alignment: Alignment.center,
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              '$title $count',
              style: _style(
                12,
                color: selected ? Colors.white : s.ink,
                bold: true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _reminder(
    StockReminder r, {
    required bool overview,
    bool showCode = false,
  }) {
    final (kind, tone, bg) = switch (r.side) {
      StockSide.buy => ('买', s.accent, s.lilac),
      StockSide.sell => ('卖', s.warning, s.amber),
      StockSide.watch => ('观', s.sub, s.neutral),
    };
    final (label, badgeTone, badgeBg) = switch (r.state) {
      StockReminderState.waiting => ('待触发', s.warning, s.amber),
      StockReminderState.review => ('达价待确认', s.accent, s.lilac),
      StockReminderState.noQuote => ('行情待核对', s.warning, s.amber),
      StockReminderState.observing => ('仅观察', s.sub, s.neutral),
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: s.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(kind, style: _style(16, color: tone, bold: true)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  showCode && r.code.isNotEmpty
                      ? '${r.name} · ${r.code}'
                      : r.name,
                  style: _style(16, bold: true),
                ),
                Text(r.condition, style: _style(12, color: s.sub)),
                if (r.detail.isNotEmpty && !_hideValues)
                  Text(
                    r.detail,
                    style: _style(12, color: s.sub),
                    maxLines: overview ? 1 : null,
                    overflow: overview ? TextOverflow.ellipsis : null,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(30),
            ),
            child: Text(label, style: _style(12, color: badgeTone, bold: true)),
          ),
        ],
      ),
    );
  }

  Widget _concentration(StockSnapshot data) => Material(
    color: s.amber,
    borderRadius: BorderRadius.circular(17),
    child: InkWell(
      onTap: () => _go(1),
      borderRadius: BorderRadius.circular(17),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, size: 23, color: s.warning),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '集中度：最大一项占自有持仓 ${_pct(data.concentration)}',
                style: _style(14, color: s.warning, bold: true),
              ),
            ),
            Icon(Icons.chevron_right, color: s.warning),
          ],
        ),
      ),
    ),
  );

  Widget _holdings(StockSnapshot data, {bool overview = false}) => _card([
    Row(
      children: [
        Expanded(child: Text('我的持仓', style: _style(18, bold: true))),
        if (overview)
          TextButton(
            onPressed: () => _go(1),
            style: TextButton.styleFrom(
              foregroundColor: s.accent,
              minimumSize: const Size(64, 44),
            ),
            child: const Text('查看全部 →'),
          ),
      ],
    ),
    if (!overview) Text('仅显示自有持仓，市值和今日盈亏单位为元', style: _style(12, color: s.sub)),
    if (data.holdings.isEmpty)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text('暂无自有持仓记录。', style: _style(14, color: s.sub)),
            ),
            TextButton(
              onPressed: _openNativeTools,
              style: TextButton.styleFrom(
                foregroundColor: s.accent,
                minimumSize: const Size(64, 44),
              ),
              child: const Text('去导入持仓'),
            ),
          ],
        ),
      ),
    for (final h in overview ? data.holdings.take(3) : data.holdings)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(h.name, style: _style(14, bold: true)),
                  if (!overview && h.code.isNotEmpty)
                    Text(h.code, style: _style(12, color: s.sub)),
                ],
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              flex: 3,
              child: Text(
                _money(h.value),
                textAlign: TextAlign.end,
                style: _style(14, figures: true),
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              flex: 3,
              child: Text(
                _money(h.day, signed: true),
                textAlign: TextAlign.end,
                style: _style(14, color: _change(h.day), figures: true),
              ),
            ),
          ],
        ),
      ),
  ]);

  List<StockReminder> _dueNow(StockSnapshot data) => data.reminders
      .where((r) => r.state == StockReminderState.review)
      .toList();

  /// 总览上的「达价待确认」：只放今天真的按计划到了价的档位。
  Widget _dueReview(StockSnapshot data) {
    final due = _dueNow(data);
    return _card([
      Row(
        children: [
          Icon(Icons.bolt_rounded, color: s.accent, size: 24),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '达价待确认 · ${due.length} 项',
              style: _style(18, bold: true),
            ),
          ),
          TextButton(
            onPressed: () => _go(2),
            style: TextButton.styleFrom(
              foregroundColor: s.accent,
              minimumSize: const Size(64, 44),
            ),
            child: const Text('全部提醒 →'),
          ),
        ],
      ),
      Text('快照价格已到计划档位，请到券商核对行情和数量', style: _style(12, color: s.sub)),
      const SizedBox(height: 4),
      for (final r in due.take(5))
        InkWell(
          onTap: () => _openCode(r.code),
          child: _reminder(r, overview: true, showCode: true),
        ),
      if (due.length > 5)
        Text(
          '还有 ${due.length - 5} 项，点「全部提醒 →」查看',
          style: _style(12, color: s.sub),
        ),
    ]);
  }

  void _openCode(String code) {
    for (final group in StockGroup.values) {
      for (final row
          in _snapshot?.instruments[group] ?? const <StockInstrument>[]) {
        if (row.code == code) {
          _openInstrument(row);
          return;
        }
      }
    }
    _openNativeTools();
  }

  String _attention(StockSnapshot data) {
    final count = data.reminders
        .where(
          (r) =>
              r.state == StockReminderState.review ||
              r.state == StockReminderState.noQuote,
        )
        .length;
    return '$count 项待关注 · 不自动下单';
  }

  Widget _shortcut(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback tap,
  ) => Material(
    color: s.paper,
    borderRadius: BorderRadius.circular(17),
    child: ListTile(
      leading: Icon(icon, color: s.accent),
      onTap: tap,
      title: Text(title, style: _style(15, bold: true)),
      subtitle: Text(subtitle, style: _style(12, color: s.sub)),
      trailing: Icon(Icons.chevron_right, color: s.sub),
    ),
  );

  String _turnover(double? value) => value == null
      ? '—'
      : value >= 10000
      ? '${(value / 10000).toStringAsFixed(2)} 万亿'
      : '${value.round()} 亿';

  Widget _heat(MarketHeat? heat) {
    final bars = [
      ...?heat?.series.reversed.take(19).toList().reversed,
      if (heat?.estimatedAmount case final double value) value,
    ];
    final max = bars.fold(1.0, (a, b) => a > b ? a : b);
    return _card([
      Wrap(
        spacing: 10,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('市场热度', style: _style(17, bold: true)),
          Text(
            heat?.ratio == null ? '—' : '${heat!.ratio!.toStringAsFixed(2)}×',
            style: _style(23, bold: true, color: s.accent, figures: true),
          ),
          if (heat != null && heat.label.isNotEmpty)
            Text(
              '${heat.label}${heat.estimated ? ' · 估' : ''}',
              style: _style(12, color: s.sub),
            ),
        ],
      ),
      if (bars.isNotEmpty) ...[
        const SizedBox(height: 8),
        ExcludeSemantics(
          child: SizedBox(
            height: 48,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < bars.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.3),
                      child: Container(
                        height: (46 * bars[i] / max).clamp(2.0, 46.0),
                        decoration: BoxDecoration(
                          color:
                              i == bars.length - 1 &&
                                  heat?.estimatedAmount != null
                              ? s.accent
                              : s.spark,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
      const SizedBox(height: 5),
      Text('沪深两市成交额 ÷ 近 40 个交易日中位数', style: _style(12, color: s.sub)),
      if (heat != null)
        Text(
          [
            '${heat.current ? '今日' : (heat.date.isNotEmpty ? stockStamp(heat.date) : '最近一日')} ${_turnover(heat.amount)}',
            if (heat.estimated && heat.estimatedAmount != null)
              '折全天 ${_turnover(heat.estimatedAmount)}',
            '中位数 ${_turnover(heat.median)}',
          ].join(' · '),
          style: _style(13),
        ),
    ]);
  }

  String _price(double? value) => value == null ? '—' : stockPrice(value);

  Future<void> _openNativeTools({StockInstrument? row}) async {
    final service = widget.service;
    if (service == null) {
      widget.openTools();
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => StockToolsPage(
          service: service,
          openLegacy: widget.openTools,
          initialCode: row?.code,
          initialName: row?.name,
        ),
      ),
    );
    if (mounted && !_loading) await _refresh();
  }

  void _openInstrument(StockInstrument row) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => StockDetailPage(
          row: row,
          hideValues: _hideValues,
          service: widget.service,
          openTools: () => _openNativeTools(row: row),
        ),
      ),
    );
  }

  List<Widget> _marketList(StockSnapshot data) {
    final sort =
        _sort[_group] ??
        (_group == StockGroup.ths ? StockSort.byChange : StockSort.strength);
    final rows = data.sorted(_group, sort);
    return [
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final (g, label) in const [
            (StockGroup.held, '持仓'),
            (StockGroup.watch, '关注'),
            (StockGroup.ths, '同花顺'),
          ])
            ChoiceChip(
              label: Text(label),
              selected: _group == g,
              selectedColor: s.lilac,
              backgroundColor: s.paper,
              onSelected: (_) => setState(() => _group = g),
            ),
        ],
      ),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          PopupMenuButton<StockSort>(
            tooltip: '排序',
            initialValue: sort,
            onSelected: (choice) => setState(() => _sort[_group] = choice),
            itemBuilder: (_) => [
              for (final (mode, label) in const [
                (StockSort.strength, '强弱从高到低'),
                (StockSort.weakest, '强弱从低到高'),
                (StockSort.byChange, '涨幅从高到低'),
                (StockSort.byValue, '自有市值从高到低'),
                (StockSort.byBuyDistance, '距买一由近到远（带符号）'),
              ])
                if (mode != StockSort.byValue || _group == StockGroup.held)
                  PopupMenuItem(value: mode, child: Text(label)),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(switch (sort) {
                    StockSort.strength => '强弱从高到低',
                    StockSort.weakest => '强弱从低到高',
                    StockSort.byChange => '涨幅从高到低',
                    StockSort.byValue => '自有市值从高到低',
                    StockSort.byBuyDistance => '按距买一排序',
                  }, style: _style(13, color: s.accent)),
                  Icon(Icons.arrow_drop_down, size: 18, color: s.accent),
                ],
              ),
            ),
          ),
          if (_group == StockGroup.ths)
            TextButton(
              onPressed: _loading || widget.loadThs == null
                  ? null
                  : () => _refresh(refreshThs: true),
              child: const Text('同步同花顺'),
            ),
        ],
      ),
      if (_group == StockGroup.ths &&
          (data.thsStale || data.thsSyncedAt.isNotEmpty))
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '${data.thsStale ? '同步未更新，可能是旧列表' : '同花顺已同步'}${data.thsSyncedAt.isEmpty ? '' : ' · ${data.thsSyncedAt}'}',
            style: _style(12, color: s.sub),
          ),
        ),
      if (rows.isEmpty)
        _card([
          Row(
            children: [
              Expanded(
                child: Text('这个分组暂无标的。', style: _style(14, color: s.sub)),
              ),
              TextButton(
                onPressed: _openNativeTools,
                style: TextButton.styleFrom(
                  foregroundColor: s.accent,
                  minimumSize: const Size(64, 44),
                ),
                child: const Text('去导入'),
              ),
            ],
          ),
        ]),
      for (final (index, row) in rows.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _group == StockGroup.held
              ? _holdingCard(row, legend: index == 0)
              : _instrumentCard(row, legend: index == 0),
        ),
      const SizedBox(height: 6),
      _shortcut(Icons.work_outline, '股票工具', '截图识别、网格重算、评级队列', _openNativeTools),
    ];
  }

  Color _moveColor(double? move) => switch (move) {
    final double n when n > 0 => s.up,
    final double n when n < 0 => s.down,
    _ => s.ink,
  };

  String _signedPct(double value, {int digits = 2}) =>
      '${value > 0 ? '+' : ''}${value.toStringAsFixed(digits)}%';

  Widget _holdingTag(
    String label, {
    bool warning = false,
    bool primary = false,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color: warning
          ? s.amber
          : primary
          ? s.lilac
          : s.neutral,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 6),
      child: Text(
        label,
        style: _style(
          12,
          bold: true,
          color: warning
              ? s.warning
              : primary
              ? s.accent
              : s.sub,
        ),
      ),
    ),
  );

  Widget _holdingLevel(
    String label,
    double value, {
    Color? color,
    int? digits,
  }) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: '$label '),
        TextSpan(
          text: digits == null ? _price(value) : value.toStringAsFixed(digits),
          style: _style(12, color: color, bold: true, figures: true),
        ),
      ],
    ),
    style: _style(12, color: color ?? s.sub, figures: true),
  );

  Widget _holdingCard(StockInstrument row, {bool legend = false}) {
    final custody = row.n('custody_shares') ?? 0;
    final cost = row.n('own_cost') ?? (custody == 0 ? row.n('cost') : null);
    final pnl = row.n('own_pnl') ?? (custody == 0 ? row.n('pnl') : null);
    final pnlPct =
        row.n('own_pnl_pct') ?? (custody == 0 ? row.n('pnl_pct') : null);
    final count =
        row.n('own_shares') ?? (custody == 0 ? row.n('shares') : null);
    final holdingText = _hideValues
        ? '成本 •••• · 股数 ••••'
        : [
            '成本 ${_price(cost)}',
            if (custody > 0)
              '自有 ${count?.round() ?? '—'} 股'
            else
              '${count?.round() ?? '—'} 股',
            if (custody > 0) '代持 ${custody.round()} 股',
          ].join(' · ');
    final profitText = _hideValues
        ? '浮盈亏 ••••'
        : [
            if (pnlPct != null) _signedPct(pnlPct),
            if (pnl != null) '${_money(pnl, signed: true)} 元',
            if (pnl == null && pnlPct == null) '浮盈亏 —',
          ].join(' · ');
    final rating = row.t('rating');
    final quote = row.price;
    final quoteColor = _moveColor(row.change);
    final lo = row.level('buy3') ?? row.level('buy1');
    final hi = row.level('sell3') ?? row.level('sell1');
    final tiers = row.tiers..sort((a, b) => a.price.compareTo(b.price));
    final current = row.current ? quote : null;
    return Material(
      color: s.paper,
      borderRadius: BorderRadius.circular(17),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openInstrument(row),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(row.name, style: _style(16, bold: true)),
                        Text(
                          '${row.code} · ${row.t('group').isEmpty ? '持仓' : row.t('group')}',
                          style: _style(12, color: s.sub),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Align(
                      alignment: Alignment.topRight,
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _price(quote),
                            style: _style(
                              20,
                              color: quoteColor,
                              bold: true,
                              figures: true,
                            ),
                          ),
                          if (row.change case final double change)
                            Text(
                              _signedPct(change),
                              style: _style(
                                12,
                                color: quoteColor,
                                bold: true,
                                figures: true,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  _holdingTag(
                    rating.isEmpty ? '未评级' : rating,
                    primary: rating.isNotEmpty,
                  ),
                  if (row.t('valuation').isNotEmpty)
                    _holdingTag(row.t('valuation')),
                  if (row.t('candidate').isNotEmpty)
                    _holdingTag(row.t('candidate')),
                  if (row.gridExpired)
                    _holdingTag('网格过期 · 待重算', warning: true)
                  else if (row.gridInvalid)
                    _holdingTag('网格失效 · 停用档位', warning: true)
                  else if (row.gridZone.isNotEmpty)
                    _holdingTag(row.gridZone),
                  if (!row.current && quote != null) _holdingTag('非今日行情'),
                  if (row.ratingStale)
                    _holdingTag(
                      '${row.lastFinancial.isEmpty ? '季报' : row.lastFinancial}已出 · 待重评',
                      warning: true,
                    )
                  else if (row.reportSoon)
                    _holdingTag(
                      '${row.nextFinancialLabel.isEmpty ? '季报' : row.nextFinancialLabel}快出了',
                    ),
                ],
              ),
              if (lo != null && hi != null && hi > lo) ...[
                _holdingBand(lo, hi, current, [
                  for (final key in ['buy2', 'center', 'sell1', 'sell2'])
                    if (row.level(key) case final double price)
                      (price: price, color: s.paper),
                ], legend: legend),
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    for (final (label, key) in const [
                      ('买3', 'buy3'),
                      ('买1', 'buy1'),
                      ('中轴', 'center'),
                      ('卖1', 'sell1'),
                      ('卖3', 'sell3'),
                    ])
                      if (row.level(key) case final double price)
                        _holdingLevel(label, price),
                  ],
                ),
              ],
              if (tiers.isNotEmpty) ...[
                _holdingBand(
                  current != null && current < tiers.first.price
                      ? current
                      : tiers.first.price,
                  current != null && current > tiers.last.price
                      ? current
                      : tiers.last.price,
                  current,
                  [
                    for (final tier in tiers)
                      (price: tier.price, color: _tierColor(tier)),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  children: [
                    for (final tier in tiers)
                      _holdingLevel(
                        '${tier.label.isNotEmpty
                            ? tier.label
                            : tier.side == StockSide.buy
                            ? '买入'
                            : '卖出'}${_tierDone(tier) ? '✓' : ''}',
                        tier.price,
                        color: _tierColor(tier),
                        digits: tier.price < 10 ? 3 : 2,
                      ),
                  ],
                ),
              ],
              if (row.strength != null || row.volumeLabel.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 3,
                  children: [
                    if (row.strength case final double strength)
                      Text(
                        '强弱 ${strength.round()}${row.strengthLabel.isEmpty ? '' : ' · ${row.strengthLabel}'}',
                        style: _style(13, bold: true),
                      ),
                    if (row.volumeLabel.isNotEmpty)
                      _holdingTag(row.volumeLabel, warning: true),
                    if (row.trendReturn case final double ret)
                      Text(
                        '40 日 ${_signedPct(ret, digits: 1)}',
                        style: _style(12, color: _moveColor(ret)),
                      ),
                    if (row.trendRatio case final double ratio)
                      Text(
                        '比值 ${ratio.toStringAsFixed(2)}',
                        style: _style(12, color: s.sub),
                      ),
                  ],
                ),
              ],
              Divider(height: 16, color: s.line),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runSpacing: 4,
                  spacing: 8,
                  children: [
                    Text(holdingText, style: _style(12, color: s.sub)),
                    Text(
                      profitText,
                      style: _style(
                        12,
                        color: _hideValues ? s.sub : _moveColor(pnlPct ?? pnl),
                        bold: true,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _tierDone(StockPlanTier tier) =>
      tier.status == 'bought' || tier.status == 'sold';

  Color _tierColor(StockPlanTier tier) => _tierDone(tier)
      ? s.sub
      : tier.side == StockSide.buy
      ? s.down
      : s.up;

  Widget _holdingBand(
    double low,
    double high,
    double? current,
    List<({double price, Color color})> marks, {
    bool legend = false,
  }) {
    double position(double price) => high <= low
        ? 0.0
        : ((price - low) / (high - low)).clamp(0.0, 1.0) * 2 - 1;
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 14,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    height: 9,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      gradient: LinearGradient(
                        colors: [s.gridBuy, s.gridMid, s.gridSell],
                      ),
                    ),
                  ),
                  for (final mark in marks)
                    Align(
                      alignment: Alignment(position(mark.price), 0),
                      child: Container(width: 2, height: 9, color: mark.color),
                    ),
                  if (current != null)
                    Align(
                      alignment: Alignment(position(current), 0),
                      child: Container(
                        width: 11,
                        height: 14,
                        decoration: BoxDecoration(
                          color: s.ink,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: s.paper, width: 2),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (legend)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '绿=低吸区 · 白刻度=网格位 · 深块=现价 · 红=高抛区',
                  style: _style(12, color: s.sub),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _instrumentCard(
    StockInstrument row, {
    bool legend = false,
  }) => Material(
    color: s.paper,
    borderRadius: BorderRadius.circular(17),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => _openInstrument(row),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(row.name, style: _style(17, bold: true))),
                const SizedBox(width: 7),
                if (row.strength != null)
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: s.lilac,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '强弱 ${row.strength!.round()}${row.strengthLabel.isEmpty ? '' : ' · ${row.strengthLabel}'}',
                        style: _style(12, bold: true, color: s.accent),
                      ),
                    ),
                  ),
              ],
            ),
            Text(
              '${row.code}${row.light ? ' · 仅行情' : ''}',
              style: _style(12, color: s.sub),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  _price(row.price),
                  style: _style(22, bold: true, figures: true),
                ),
                if (row.change != null)
                  Text(
                    '${stockMoney(row.change, signed: true)}%',
                    style: _style(
                      13,
                      color: row.change! > 0
                          ? s.up
                          : row.change! < 0
                          ? s.down
                          : s.sub,
                      bold: true,
                    ),
                  ),
                if (!row.current && row.price != null)
                  Text('非今日行情', style: _style(12, color: s.sub)),
                if (row.volumeLabel.isNotEmpty)
                  Text(row.volumeLabel, style: _style(12, color: s.warning)),
              ],
            ),
            if (!row.light) ...[
              Divider(color: s.line),
              if (row.gridUsable &&
                  (row.level('buy1') != null ||
                      row.level('sell1') != null)) ...[
                Row(
                  children: [
                    for (final (label, value, color) in [
                      ('买 1', row.level('buy1'), s.down),
                      ('快照价', row.price, s.ink),
                      ('卖 1', row.level('sell1'), s.up),
                    ])
                      Expanded(
                        child: Column(
                          children: [
                            Text(label, style: _style(12, color: s.sub)),
                            Text(
                              _price(value),
                              style: _style(14, color: color, bold: true),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                _GridPriceBar(row: row, skin: s),
              ] else
                Text(
                  row.gridExpired
                      ? '网格过期 · 待重算'
                      : row.gridInvalid
                      ? '网格破位 · 停用档位'
                      : '未提供网格参考价',
                  style: _style(12, color: row.hasGrid ? s.warning : s.sub),
                ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _buyPlan(StockSnapshot data) {
    final plan = data.buyPlan;
    return Material(
      color: s.paper,
      borderRadius: BorderRadius.circular(17),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text('网格买单测算', style: _style(16, bold: true)),
        subtitle: Text('首选、备选及排除原因 · 仅供核对', style: _style(12, color: s.sub)),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (plan.candidates.isEmpty)
            Text(
              plan.reason.isEmpty ? '暂无测算候选。' : plan.reason,
              style: _style(14),
            ),
          for (final (index, item) in plan.candidates.indexed) ...[
            Text(
              '${index == 0 ? '首选' : '备选'} · ${item.name} ${item.code}${data.instrument(item.code)?.current == true ? '' : ' · 行情待核对'}',
              style: _style(14, bold: true),
            ),
            Text(
              '快照 ${_price(item.price)} · 限价 ${_price(item.limit)} · 止损参考 ${_price(item.stop)}',
              style: _style(13, color: s.sub),
            ),
            Text(
              '测算 ${_hideValues ? '••••' : item.shares?.round() ?? '—'} 股 · 金额 ${_money(item.amount)} 元',
              style: _style(13, color: s.sub),
            ),
            const SizedBox(height: 6),
          ],
          if (plan.blocked.isNotEmpty) ...[
            Divider(color: s.line),
            Text('排除项', style: _style(14, bold: true)),
            for (final item in plan.blocked)
              Text(
                '${item.label} · ${item.count} 只',
                style: _style(13, color: s.sub),
              ),
          ],
          Text('不是券商委托，行情、资金与数量请独立核对。', style: _style(12, color: s.sub)),
        ],
      ),
    );
  }

  Widget _settings() => _card([
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: _hideValues,
      onChanged: (v) => setState(() => _hideValues = v),
      title: const Text('隐藏市值、盈亏与占比'),
    ),
    Text('当前数据源未提供账户总资产与可用资金，股票仓位不做估算。', style: _style(12, color: s.sub)),
    if (widget.service != null)
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.work_outline, color: s.accent),
        onTap: _openNativeTools,
        title: const Text('股票工具'),
        subtitle: const Text('截图识别、网格重算、评级队列'),
        trailing: const Icon(Icons.chevron_right),
      ),
    const SizedBox(height: 8),
    ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: widget.openTools,
      title: const Text('原股票工具'),
      subtitle: const Text('持仓导入、评级、网格和研究报告'),
      trailing: const Icon(Icons.chevron_right),
    ),
  ]);
}

class _StockSkin {
  _StockSkin(this.dark);
  final bool dark;
  Color _c(int light, int night) => Color(dark ? night : light);
  Color get bg => _c(0xfffaf8f5, 0xff201d25);
  Color get paper => _c(0xffffffff, 0xff2c2732);
  Color get sage => _c(0xffeef3ec, 0xff27342d);
  Color get spark => _c(0xff99ab9c, 0xff8ba693);
  Color get gridBuy => _c(0xffbfe4d1, 0xff3a6455);
  Color get gridMid => _c(0xffe8eef4, 0xff4a4655);
  Color get gridSell => _c(0xfff0b8ad, 0xff7b474c);
  Color get ink => _c(0xff302b40, 0xfff4eef7);
  Color get sub => _c(0xff645f6e, 0xffcdc3d6);
  Color get line => _c(0xffeeebee, 0xff4a4251);
  Color get solid => _c(0xff6f588e, 0xff785e96);
  Color get accent => _c(0xff6f588e, 0xffdecbfa);
  Color get lilac => _c(0xffeee6f6, 0xff453754);
  Color get neutral => _c(0xfff5f3f6, 0xff38313f);
  Color get amber => _c(0xfffff0da, 0xff483522);
  Color get warning => _c(0xff754814, 0xfff9cb8c);
  Color get up => _c(0xffa23232, 0xffff9f9f);
  Color get down => _c(0xff18704f, 0xff92dfba);
}
