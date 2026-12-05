// Read-only projection of the existing /api/stocks/dashboard contract.

enum StockSide { buy, sell, watch }

enum StockReminderState { waiting, review, noQuote, observing }

typedef StockReminder = ({
  StockSide side,
  StockReminderState state,
  String name,
  String code,
  String condition,
  String detail,
});

typedef StockHolding = ({
  String name,
  String code,
  double? value,
  double? day,
  double? shares,
});

enum StockGroup { held, watch, ths }

enum StockSort { strength, weakest, byValue, byBuyDistance, byChange }

class MarketHeat {
  MarketHeat(Map data, {required String today})
    : ratio = _number(data['ratio']),
      amount = _positive(data['amount_yi']),
      estimatedAmount = _positive(data['est_yi']),
      median = _positive(data['median_yi']),
      estimated = data['estimated'] == true,
      date = _text(data['date']),
      label = _text(data['label']),
      current = _text(data['date']).startsWith(today),
      series = List.unmodifiable([
        if (data['series'] is List)
          for (final v in data['series'] as List)
            if (_positive(v) case final double point) point,
      ]);
  final double? ratio, amount, estimatedAmount, median;
  final bool estimated, current;
  final String date, label;
  final List<double> series;
}

class StockInstrument {
  StockInstrument(Map row, {required String today})
    : _row = Map.unmodifiable(row),
      current = _text(row['quote_time']).startsWith(today);
  final Map _row;
  final bool current;
  String get code => _text(_row['code']);
  String get name => _name(_row);
  String get quoteTime => _text(_row['quote_time']);
  bool get light => _row['light'] == true;
  bool get canRate => !light && RegExp(r'^[02346789][0-9]{5}$').hasMatch(code);
  double? get price => _positive(_row['price']);
  double? get change => n('chg_pct');
  double? get ownValue => n('own_market_value');
  double? n(String key) => _number(_row[key]);
  String t(String key) => _text(_row[key]);
  Map get _trend => _map(_row['trend']);
  Map get _grid => _map(_row['grid']);
  Map get _report => _map(_row['report']);
  Map get _plan => _map(_row['plan']);
  double? get strength => _number(_trend['score']);
  String get strengthLabel => _text(_trend['label']);
  double? get trendReturn => _number(_trend['ret_pct']);
  double? get trendRatio => _number(_trend['ratio']);
  String get volumeLabel {
    final volume = _map(_row['volume']);
    return volume['surge'] == true
        ? (volume['tier'] == 'unusual' ? '异动' : '放量')
        : '';
  }

  bool get hasGrid => _grid.isNotEmpty;
  bool get gridExpired => _grid['expired'] == true;
  String get gridDate => _text(_grid['date']);
  String get gridZone => _text(_grid['zone']);
  bool get gridInvalid {
    final key = _text(_grid['zone_key']);
    return key.startsWith('break_') ||
        key.startsWith('trend_') ||
        _text(_grid['state']).startsWith('BREAKOUT_');
  }

  bool get gridUsable => hasGrid && !gridExpired && !gridInvalid;
  double? level(String key) => gridUsable ? _positive(_grid[key]) : null;
  double? get buyDistance => gridUsable ? _number(_grid['to_buy1_pct']) : null;
  bool get ratingStale => _report['stale'] == true;
  bool get reportSoon => _report['alert'] == 'soon';
  String get nextFinancialLabel => _text(_report['next_label']);
  String get lastFinancial => _text(_report['latest_label']);
  String get nextFinancial => _text(_report['next_date']);
  String get planGate => _text(_plan['gate']);
  String get planBasis => _text(_plan['basis']);
  List<StockPlanTier> get tiers => [
    for (final side in [StockSide.buy, StockSide.sell])
      for (final row in _maps(_plan[side == StockSide.buy ? 'buys' : 'sells']))
        if (_positive(row['price']) case final double price)
          (
            side: side,
            label: _text(row['label']),
            price: price,
            status: _text(row['status']),
            note: _text(row['note']),
            action: _text(row['action']),
            shares: _positive(row['shares']),
          ),
  ];
}

typedef StockPlanTier = ({
  StockSide side,
  String label,
  double price,
  String status,
  String note,
  String action,
  double? shares,
});
typedef StockCandidate = ({
  String code,
  String name,
  double? price,
  double? limit,
  double? shares,
  double? stop,
  double? amount,
});

class StockBuyPlan {
  StockBuyPlan(Map raw)
    : reason = _text(raw['reason']),
      candidates = List.unmodifiable([
        if (raw['ok'] == true)
          for (final row in [_map(raw['primary']), ..._maps(raw['alternates'])])
            if (_text(row['code']).isNotEmpty)
              (
                code: _text(row['code']),
                name: _name(row),
                price: _positive(row['price']),
                limit: _positive(row['limit']),
                shares: _positive(row['shares']),
                stop: _positive(row['stop']),
                amount: _positive(row['amount']),
              ),
      ]),
      blocked = List.unmodifiable([
        for (final (key, label) in const [
          ('no_grid', '未提供网格'),
          ('expired', '网格过期'),
          ('state', '状态不适用'),
          ('below_lower', '跌破下沿'),
          ('above_buy1', '尚未到买一'),
          ('weak_trend', '强弱分过低'),
        ])
          if (_positive(_map(raw['blocked'])[key]) case final double count)
            (label: label, count: count.round()),
      ]);
  final String reason;
  final List<StockCandidate> candidates;
  final List<({String label, int count})> blocked;
}

class StockSnapshot {
  StockSnapshot.fromJson(Map<String, Object?> body, {required DateTime now}) {
    if (body['ok'] != true ||
        body['summary'] is! Map ||
        body['groups'] is! List) {
      throw const FormatException('没有可用的股票快照');
    }
    asOf = _text(body['as_of']);
    final marketDate = now.toUtc().add(const Duration(hours: 8));
    final iso = marketDate.toIso8601String().substring(0, 10);
    final compact = iso.replaceAll('-', '');
    bool datedToday(Map row) => _text(row['quote_time']).startsWith(compact);
    final groups = {
      for (final g in _maps(body['groups'])) g['key']: _maps(g['rows']),
    };
    final held = groups['held'];
    if (held == null) throw const FormatException('快照缺少持仓分组');
    final ownRows = held
        .where((r) => (_number(r['own_shares']) ?? 0) > 0)
        .toList();
    final valuesReady =
        ownRows.isNotEmpty &&
        ownRows.every((r) => _positive(r['own_market_value']) != null);
    final dayReady =
        valuesReady &&
        ownRows.every(
          (r) => datedToday(r) && _number(r['own_day_pnl']) != null,
        );
    final own = _map(_map(body['summary'])['own']);
    marketValue = valuesReady ? _positive(own['market_value']) : null;
    day = dayReady ? _number(own['day_pnl']) : null;
    final prev = (marketValue ?? 0) - (day ?? 0);
    dayPct = day != null && prev > 0 ? day! / prev * 100 : null;
    accumulated =
        valuesReady &&
            ownRows.every((r) => _number(r['own_cost_value']) != null)
        ? _number(own['accum'])
        : null;
    holdings = List.unmodifiable(
      [
        for (final r in ownRows)
          (
            name: _name(r),
            code: _text(r['code']),
            value: _positive(r['own_market_value']),
            day: datedToday(r) ? _number(r['own_day_pnl']) : null,
            shares: _positive(r['own_shares']),
          ),
      ]..sort((a, b) => (b.value ?? -1).compareTo(a.value ?? -1)),
    );
    final ownTotal = marketValue;
    if (ownTotal != null && holdings.isNotEmpty) {
      final top = holdings.first.value! / ownTotal * 100;
      concentration = top <= 100.01 ? top.clamp(0, 100).toDouble() : null;
    }

    final heatData = _map(body['heat']);
    heat = heatData['ok'] == true ? MarketHeat(heatData, today: compact) : null;
    trading = body['trading'] == true;
    final thsMeta = _map(
      _maps(body['groups'])
          .where((g) => g['key'] == 'ths')
          .firstOrNull?['meta'],
    );
    thsStale = thsMeta['stale'] == true || _text(thsMeta['error']).isNotEmpty;
    thsSyncedAt = _text(thsMeta['synced_at']);
    buyPlan = StockBuyPlan(_map(body['buy_order']));
    final tracked = <String, Map>{
      for (final r in [...?groups['ths'], ...?groups['watch'], ...held])
        if (_text(r['code']).isNotEmpty) _text(r['code']): r,
    };
    final primaryRows = <String, Map>{
      for (final r in [...?groups['watch'], ...held]) _text(r['code']): r,
    };
    instruments = Map.unmodifiable({
      for (final g in StockGroup.values)
        g: List<StockInstrument>.unmodifiable([
          for (final r in groups[g.name] ?? const <Map>[])
            if (_text(r['code']).isNotEmpty)
              StockInstrument(
                g == StockGroup.ths ? (primaryRows[_text(r['code'])] ?? r) : r,
                today: compact,
              ),
        ]),
    });
    final items = <StockReminder>[];
    for (final entry in tracked.entries) {
      final row = entry.value;
      final plan = _map(row['plan']);
      final price = datedToday(row) ? _positive(row['price']) : null;
      for (final side in [StockSide.buy, StockSide.sell]) {
        final sell = side == StockSide.sell;
        if (sell && _positive(row['own_shares']) == null) continue;
        for (final tier in _maps(plan[sell ? 'sells' : 'buys'])) {
          final target = _positive(tier['price']);
          if (target == null || tier['status'] != 'pending') continue;
          final state = price == null
              ? StockReminderState.noQuote
              : (sell ? price >= target : price <= target)
              ? StockReminderState.review
              : StockReminderState.waiting;
          final shares = _positive(tier['shares']);
          final action = _text(tier['action']);
          final detail = [
            if (sell)
              action.isEmpty ? '计划数量未提供，请核对可卖数量' : action
            else if (shares != null && shares == shares.roundToDouble())
              '计划数量 ${shares.toStringAsFixed(0)}'
            else
              '计划数量未提供',
            _text(tier['note']),
            if (!sell && _text(plan['gate']).isNotEmpty) _text(plan['gate']),
          ].where((s) => s.isNotEmpty).join(' · ');
          items.add((
            side: side,
            state: state,
            name: _name(row),
            code: entry.key,
            condition:
                '${_text(tier['label'])} · ${sell ? '≥' : '≤'} ${stockPrice(target)} 元',
            detail: detail,
          ));
        }
      }
    }
    // Retain the former grid buy entry, without treating a budget estimate as an order.
    final buy = _map(body['buy_order']);
    if (buy['ok'] == true) {
      final primary = _map(buy['primary']);
      final code = _text(primary['code']);
      final row = tracked[code];
      if (row != null) {
        final target = _positive(_map(row['grid'])['buy1']);
        final shares = _positive(primary['shares']);
        final current = datedToday(row) && _positive(row['price']) != null;
        items.add((
          side: StockSide.buy,
          state: current
              ? StockReminderState.review
              : StockReminderState.noQuote,
          name: _name(row),
          code: code,
          condition: target == null
              ? '原今日买单 · 网格买 1'
              : '网格买 1 · ≤ ${stockPrice(target)} 元',
          detail: shares == null
              ? '预算测算仅供核对'
              : '测算数量 ${shares.toStringAsFixed(0)} · 仅供核对',
        ));
      }
    }
    final observed = <String>{};
    for (final r in _maps(body['stale'])) {
      final code = _text(r['code']);
      if (code.isEmpty || !observed.add(code)) continue;
      items.add((
        side: StockSide.watch,
        state: StockReminderState.observing,
        name: _name(r),
        code: code,
        condition: '财报评级待更新',
        detail: _text(r['latest_label']),
      ));
    }
    const priority = {
      StockReminderState.review: 0,
      StockReminderState.noQuote: 1,
      StockReminderState.waiting: 2,
      StockReminderState.observing: 3,
    };
    items.sort((a, b) {
      final rank = priority[a.state]!.compareTo(priority[b.state]!);
      return rank != 0 ? rank : a.side.index.compareTo(b.side.index);
    });
    reminders = List.unmodifiable(items);
  }

  late final String asOf;
  late final double? marketValue, day, dayPct, accumulated;
  double? concentration;
  late final List<StockHolding> holdings;
  late final List<StockReminder> reminders;
  late final MarketHeat? heat;
  late final bool trading, thsStale;
  late final String thsSyncedAt;
  late final StockBuyPlan buyPlan;
  late final Map<StockGroup, List<StockInstrument>> instruments;

  StockInstrument? instrument(String code) =>
      [for (final g in StockGroup.values) ...instruments[g]!]
          .where((r) => r.code == code)
          .firstOrNull;

  List<StockInstrument> sorted(StockGroup group, StockSort sort) {
    double? metric(StockInstrument row) => switch (sort) {
      StockSort.strength || StockSort.weakest => row.strength,
      StockSort.byValue => row.ownValue,
      StockSort.byBuyDistance => row.buyDistance,
      StockSort.byChange => row.change,
    };
    final asc = sort == StockSort.weakest || sort == StockSort.byBuyDistance;
    return [...instruments[group]!]..sort((a, b) {
      final av = metric(a), bv = metric(b);
      final cmp = av == null
          ? (bv == null ? 0 : 1)
          : bv == null
          ? -1
          : asc
          ? av.compareTo(bv)
          : bv.compareTo(av);
      if (cmp != 0) return cmp;
      if (sort == StockSort.byBuyDistance) {
        final quality = (b.n('rating_score') ?? -1).compareTo(
          a.n('rating_score') ?? -1,
        );
        if (quality != 0) return quality;
      }
      return a.code.compareTo(b.code);
    });
  }
}

Map _map(Object? value) => value is Map ? value : const {};
List<Map> _maps(Object? value) =>
    value is List ? value.whereType<Map>().toList() : const [];
String _text(Object? value) => value is String ? value.trim() : '';
String _name(Map row) =>
    _text(row['name']).isEmpty ? _text(row['code']) : _text(row['name']);
double? _number(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;
double? _positive(Object? value) {
  final n = _number(value);
  return n != null && n > 0 ? n : null;
}

/// 把 20261204161436 / 20261204 这类行情时间戳格式化成可读文本。
String stockStamp(String raw) {
  final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length >= 14) {
    return '${digits.substring(0, 4)}-${digits.substring(4, 6)}-'
        '${digits.substring(6, 8)} ${digits.substring(8, 10)}:'
        '${digits.substring(10, 12)}';
  }
  if (digits.length == 8) {
    return '${digits.substring(0, 4)}-${digits.substring(4, 6)}-'
        '${digits.substring(6, 8)}';
  }
  return raw;
}

String stockPrice(double value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'(?<=\.\d{2})0$'), '');

String stockMoney(double? n, {bool signed = false}) {
  if (n == null) return '—';
  if (n.abs() < .005) n = 0;
  final parts = n.abs().toStringAsFixed(2).split('.');
  final grouped = parts.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '${n < 0
      ? '−'
      : signed && n > 0
      ? '+'
      : ''}$grouped.${parts.last}';
}
