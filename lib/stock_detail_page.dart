part of 'stock_page.dart';

class StockDetailPage extends StatefulWidget {
  const StockDetailPage({
    super.key,
    required this.row,
    required this.hideValues,
    required this.service,
    required this.openTools,
  });
  final StockInstrument row;
  final bool hideValues;
  final StockService? service;
  final VoidCallback openTools;

  @override
  State<StockDetailPage> createState() => _StockDetailPageState();
}

class _StockDetailPageState extends State<StockDetailPage> {
  int _tab = 0;
  Future<StockReport>? _reportFuture;
  StockInstrument get row => widget.row;
  _StockSkin get s =>
      _StockSkin(Theme.of(context).brightness == Brightness.dark);
  TextStyle _style(double size, {Color? color, bool bold = false}) => TextStyle(
    fontSize: size,
    color: color ?? s.ink,
    height: 1.4,
    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
  );

  void _select(int i) => setState(() {
    _tab = i;
    if (i == 1 && row.canRate)
      _reportFuture ??= widget.service?.report(row.code);
  });

  String _price(double? n) => n == null ? '—' : stockPrice(n);
  String _money(double? n, {bool signed = false}) =>
      widget.hideValues ? '••••' : stockMoney(n, signed: signed);
  String _shares(double? n) =>
      widget.hideValues ? '••••' : n?.round().toString() ?? '—';
  String _text(String text) => text.isEmpty ? '—' : text;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: s.bg,
    appBar: AppBar(
      backgroundColor: s.bg,
      foregroundColor: s.ink,
      titleSpacing: 0,
      leading: BackButton(
        color: s.ink,
        style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
      ),
      title: Text(row.name, style: _style(20, bold: true)),
    ),
    body: SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 20),
            children: [
              _card('行情快照', [
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(_price(row.price), style: _style(28, bold: true)),
                    if (row.change != null)
                      Text(
                        '${stockMoney(row.change, signed: true)}%',
                        style: _style(
                          15,
                          color: row.change! > 0
                              ? s.up
                              : row.change! < 0
                              ? s.down
                              : s.sub,
                          bold: true,
                        ),
                      ),
                    if (row.volumeLabel.isNotEmpty)
                      Text(
                        row.volumeLabel,
                        style: _style(13, color: s.warning),
                      ),
                  ],
                ),
                Text(
                  [
                    row.code,
                    if (row.quoteTime.isNotEmpty) stockStamp(row.quoteTime),
                    if (!row.current && row.price != null) '非今日行情',
                  ].join(' · '),
                  style: _style(12, color: s.sub),
                ),
              ]),
              if (!row.light) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final (i, label) in const [
                      (0, '持仓'),
                      (1, '评级'),
                      (2, '网格'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: _tab == i,
                        selectedColor: s.lilac,
                        onSelected: (_) => _select(i),
                      ),
                  ],
                ),
                ...switch (_tab) {
                  1 => _rating(),
                  2 => _grid(),
                  _ => _position(),
                },
              ] else
                _card('同花顺观察池', [
                  Text(
                    '该标的仅同步行情，未提供持仓、评级或网格数据。',
                    style: _style(14, color: s.sub),
                  ),
                  _pair('成交额（亿）', stockMoney(row.n('amount'))),
                  _pair('换手率（%）', stockMoney(row.n('turnover'))),
                ]),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _card(String title, List<Widget> children, {Color? color}) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Material(
      color: color ?? s.paper,
      borderRadius: BorderRadius.circular(17),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: _style(16, bold: true)),
            const SizedBox(height: 7),
            ...children,
          ],
        ),
      ),
    ),
  );

  Widget _pair(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Text(label, style: _style(13, color: s.sub)),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 4,
          child: Text(
            value,
            style: _style(14, bold: true),
            textAlign: TextAlign.end,
          ),
        ),
      ],
    ),
  );

  List<Widget> _position() => [
    _card('持仓明细', [
      if (row.n('shares') == null && row.n('own_shares') == null)
        Text('这只标的暂无持仓记录。', style: _style(14, color: s.sub))
      else ...[
        _pair('自有股数', _shares(row.n('own_shares'))),
        _pair('代持股数', _shares(row.n('custody_shares'))),
        _pair('自有市值（元）', _money(row.ownValue)),
        _pair('自有每股成本（元）', _money(row.n('own_cost'))),
        if (row.n('broker_cost') != null)
          _pair('券商摊薄成本（元/股）', _money(row.n('broker_cost'))),
        _pair(
          '今日自有盈亏（元）',
          _money(row.current ? row.n('own_day_pnl') : null, signed: true),
        ),
        _pair('自有浮盈（元）', _money(row.n('own_pnl'), signed: true)),
        _pair('已实现盈亏（元）', _money(row.n('realized_pl'), signed: true)),
        if (!widget.hideValues && row.t('custody_note').isNotEmpty)
          Text(row.t('custody_note'), style: _style(12, color: s.sub)),
      ],
    ], color: s.sage),
    if (row.tiers.isNotEmpty)
      _card('已有买卖计划', [
        if (row.planBasis.isNotEmpty)
          Text(row.planBasis, style: _style(13, color: s.sub)),
        for (final t in row.tiers) ...[
          _pair(
            '${t.label.isEmpty ? (t.side == StockSide.buy ? '买' : '卖') : t.label} · ${_tierStatus(t.status)}',
            '${_price(t.price)} 元',
          ),
          if (!widget.hideValues &&
              (t.shares != null || t.action.isNotEmpty || t.note.isNotEmpty))
            Text(
              [
                if (t.shares != null) '${_shares(t.shares)} 股',
                t.action,
                t.note,
              ].where((v) => v.isNotEmpty).join(' · '),
              style: _style(12, color: s.sub),
            ),
        ],
        if (row.planGate.isNotEmpty)
          Text('条件：${row.planGate}', style: _style(12, color: s.warning)),
        Text('只显示已有计划，不会下单。', style: _style(12, color: s.sub)),
      ]),
  ];

  String _tierStatus(String key) => switch (key) {
    'pending' => '待触发',
    'bought' => '已买',
    'sold' => '已卖',
    _ => _text(key),
  };

  List<Widget> _grid() => [
    _card('网格买卖点', [
      if (row.gridUsable &&
          [
            for (final k in [
              'buy1',
              'buy2',
              'buy3',
              'center',
              'sell1',
              'sell2',
              'sell3',
            ])
              row.level(k),
          ].any((v) => v != null)) ...[
        Text(
          [
            row.gridDate,
            row.gridZone,
            if (!row.current) '行情非今日',
          ].where((t) => t.isNotEmpty).join(' · '),
          style: _style(12, color: s.sub),
        ),
        for (final (label, key) in const [
          ('卖 3', 'sell3'),
          ('卖 2', 'sell2'),
          ('卖 1', 'sell1'),
          ('网格中轴', 'center'),
          ('买 1', 'buy1'),
          ('买 2', 'buy2'),
          ('买 3', 'buy3'),
        ])
          _pair(label, _price(row.level(key))),
        _GridPriceBar(row: row, skin: s),
        if (row.buyDistance != null && row.current)
          _pair('距买一（带符号）', '${stockMoney(row.buyDistance, signed: true)}%'),
        Text('网格档位是参考价，不是买卖委托。', style: _style(12, color: s.sub)),
      ] else
        Text(
          row.gridExpired
              ? '网格已过期，需要重算。'
              : row.gridInvalid
              ? '网格已破位，旧档位不再有效。'
              : '未提供网格参考价。',
          style: _style(14, color: s.sub),
        ),
      if (widget.service != null && row.canRate)
        TextButton(onPressed: widget.openTools, child: const Text('前往网格重算')),
    ]),
    _card('强弱评分', [
      _pair(
        '技术面趋势',
        row.strength == null
            ? '暂无评分'
            : '${row.strength!.round()} / 100 ${row.strengthLabel}',
      ),
      if (row.trendReturn != null)
        _pair('趋势收益', '${stockMoney(row.trendReturn, signed: true)}%'),
      if (row.trendRatio != null) _pair('趋势比值', stockMoney(row.trendRatio)),
      Text('强弱是技术面趋势，不是紫苏叶基本面评级。', style: _style(12, color: s.sub)),
    ], color: s.lilac),
  ];

  List<Widget> _rating() => [
    _card('紫苏叶基本面评级', [
      if (!row.canRate)
        Text('该标的不适用个股基本面评级。', style: _style(14, color: s.sub))
      else ...[
        _pair('评级', _text(row.t('rating'))),
        _pair(
          '质量评分',
          row.n('rating_score') == null ? '—' : '${row.n('rating_score')}',
        ),
        _pair('评级日期', _text(row.t('rating_date'))),
        if (row.t('valuation').isNotEmpty) _pair('估值', row.t('valuation')),
        if (row.t('candidate').isNotEmpty) _pair('候选池', row.t('candidate')),
        if (row.t('rating_fin_as_of').isNotEmpty)
          _pair('评级财报期', row.t('rating_fin_as_of')),
        if (row.lastFinancial.isNotEmpty) _pair('最新披露', row.lastFinancial),
        if (row.nextFinancial.isNotEmpty) _pair('预计下次披露', row.nextFinancial),
        if (row.ratingStale)
          Text('已有更新财报，当前评级待更新。', style: _style(13, color: s.warning)),
        if (widget.service != null)
          TextButton(onPressed: widget.openTools, child: const Text('前往评级队列')),
      ],
    ], color: s.lilac),
    if (row.canRate)
      _card('研究报告', [
        if (_reportFuture == null)
          Text('评级报告服务暂不可用。', style: _style(14, color: s.sub))
        else
          FutureBuilder<StockReport>(
            future: _reportFuture,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done)
                return const LinearProgressIndicator();
              if (snap.hasError)
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('暂时读不到报告目录。', style: _style(14, color: s.sub)),
                    TextButton(
                      onPressed: () => setState(
                        () => _reportFuture = widget.service!.report(row.code),
                      ),
                      child: const Text('重试'),
                    ),
                  ],
                );
              final data = snap.data!;
              final versions = [
                if (data.card) ('评级数据卡', 'card', data.cardDateOnly),
                if (data.report) ('报告原文', 'md', data.reportDate),
                if (data.merged) ('网格联动页', 'merged', data.mergedDate),
              ];
              if (versions.isEmpty)
                return Text('暂无归档。', style: _style(14, color: s.sub));
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (label, source, date) in versions)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(label),
                      subtitle: Text(
                        date == null || date.isEmpty ? '归档日期未提供' : date,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => _StockReportView(
                            title: label,
                            uri: widget.service!.reportViewUri(
                              row.code,
                              source: source,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
      ]),
  ];
}

class _GridPriceBar extends StatelessWidget {
  const _GridPriceBar({required this.row, required this.skin});
  final StockInstrument row;
  final _StockSkin skin;

  @override
  Widget build(BuildContext context) {
    final lo = row.level('buy3') ?? row.level('buy1');
    final hi = row.level('sell3') ?? row.level('sell1');
    final price = row.current ? row.price : null;
    if (lo == null || hi == null || hi <= lo || price == null) {
      return const SizedBox.shrink();
    }
    final position = ((price - lo) / (hi - lo)).clamp(0.0, 1.0) * 2 - 1;
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: SizedBox(
          height: 12,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 4,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  gradient: LinearGradient(
                    colors: [skin.spark, skin.line, skin.lilac],
                  ),
                ),
              ),
              Align(
                alignment: Alignment(position, 0),
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: skin.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Read-only report, not the legacy web tool: no script or native bridge.
class _StockReportView extends StatefulWidget {
  const _StockReportView({required this.title, required this.uri});
  final String title;
  final Uri uri;

  @override
  State<_StockReportView> createState() => _StockReportViewState();
}

class _StockReportViewState extends State<_StockReportView> {
  late final WebViewController _controller;
  bool _loading = true, _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController();
    unawaited(_configure());
  }

  Future<void> _configure() async {
    try {
      await _controller.setJavaScriptMode(JavaScriptMode.disabled);
      await _controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (r) {
            final requested = Uri.tryParse(r.url)?.removeFragment();
            return requested == widget.uri
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onPageStarted: (_) {
            if (mounted)
              setState(() {
                _loading = true;
                _failed = false;
              });
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onWebResourceError: (e) {
            if (e.isForMainFrame != false) _error();
          },
          onHttpError: (e) {
            if (e.request?.uri.removeFragment() == widget.uri) _error();
          },
        ),
      );
      if (mounted) await _controller.loadRequest(widget.uri);
    } catch (_) {
      _error();
    }
  }

  void _error() {
    if (mounted)
      setState(() {
        _failed = true;
        _loading = false;
      });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_failed)
            ListTile(
              title: const Text('报告未能打开'),
              trailing: TextButton(
                onPressed: () => unawaited(_configure()),
                child: const Text('重试'),
              ),
            ),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    ),
  );
}
