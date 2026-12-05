import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'hana_data.dart';
import 'panels.dart';
import 'theme.dart';
import 'todo_client.dart';

class HanaBento extends StatelessWidget {
  const HanaBento({
    super.key,
    required this.controller,
    required this.cards,
    required this.loading,
    required this.error,
    required this.onRefresh,
    required this.onOpen,
    required this.onMenu,
    required this.onSearch,
    required this.onAssistant,
    this.projects,
    this.stock,
    this.engineer,
    this.photos,
    this.photography,
    this.todo,
    this.onTodos,
    this.dockClearance = 0,
  });

  final ScrollController controller;
  final List<PanelCard> cards;
  final bool loading;
  final String? error;
  final Future<void> Function() onRefresh;
  final ValueChanged<PanelCard> onOpen;
  final VoidCallback onMenu, onSearch, onAssistant;
  final HanaProjects? projects;
  final HanaStock? stock;
  final HanaEngineer? engineer;
  final HanaPhotos? photos;
  final HanaPhotography? photography;
  final TodoSummary? todo;
  final VoidCallback? onTodos;
  final double dockClearance;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    final byName = {for (final card in cards) card.name: card};
    final project = byName.remove('项目面板');
    final stock = byName.remove('股票面板');
    final engineer = byName.remove('工程师面板');
    final photos = byName.remove('照片墙');
    final photography = byName.remove('摄影笔记');
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            children: [
              _HanaHeader(
                onMenu: onMenu,
                onSearch: onSearch,
                onAssistant: onAssistant,
              ),
              Expanded(
                child: RefreshIndicator(
                  color: skin.chrome.purpleInk,
                  onRefresh: onRefresh,
                  child: ListView(
                    key: const PageStorageKey('hana-bento-scroll'),
                    controller: controller,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      HanaSkin.gutter,
                      0,
                      HanaSkin.gutter,
                      16 + dockClearance,
                    ),
                    children: [
                      const _Welcome(),
                      const SizedBox(height: 14),
                      if (loading)
                        LinearProgressIndicator(
                          minHeight: 2,
                          color: skin.chrome.purple,
                          backgroundColor: skin.chrome.purpleSoft,
                          semanticsLabel: '正在更新面板',
                        ),
                      if (error != null) ...[
                        _Offline(message: error!, onRetry: onRefresh),
                        const SizedBox(height: HanaSkin.gap),
                      ],
                      if (todo != null) ...[
                        _TodoTile(summary: todo!, onTap: onTodos ?? () {}),
                        const SizedBox(height: HanaSkin.gap),
                      ],
                      if (project != null) ...[
                        _ProjectTile(
                          card: project,
                          data: projects,
                          onTap: () => onOpen(project),
                        ),
                        const SizedBox(height: HanaSkin.gap),
                      ],
                      if (stock != null || engineer != null) ...[
                        _Pair(
                          children: [
                            if (stock != null)
                              _StockTile(
                                card: stock,
                                data: this.stock,
                                onTap: () => onOpen(stock),
                              ),
                            if (engineer != null)
                              _EngineerTile(
                                card: engineer,
                                data: this.engineer,
                                onTap: () => onOpen(engineer),
                              ),
                          ],
                        ),
                        const SizedBox(height: HanaSkin.gap),
                      ],
                      if (photos != null) ...[
                        _PhotoTile(
                          card: photos,
                          data: this.photos,
                          onTap: () => onOpen(photos),
                        ),
                        const SizedBox(height: HanaSkin.gap),
                      ],
                      if (photography != null) ...[
                        _PhotographyTile(
                          card: photography,
                          data: this.photography,
                          onTap: () => onOpen(photography),
                        ),
                        const SizedBox(height: HanaSkin.gap),
                      ],
                      if (byName.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 4, 0, 10),
                          child: Text(
                            '更多面板',
                            style: _type(
                              context,
                              14,
                              color: skin.chrome.muted,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        for (final card in byName.values)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: HanaSkin.gap,
                            ),
                            child: _ExtraTile(
                              card: card,
                              onTap: () => onOpen(card),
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
    );
  }
}

TextStyle _type(
  BuildContext context,
  double size, {
  FontWeight weight = FontWeight.w400,
  Color? color,
  double height = 1.40,
}) => sansStyle(
  Tokens.of(context),
  size: size,
  weight: weight,
  color: color ?? HanaSkin.of(context).chrome.ink,
  height: height,
);

class _HanaHeader extends StatelessWidget {
  const _HanaHeader({
    required this.onMenu,
    required this.onSearch,
    required this.onAssistant,
  });
  final VoidCallback onMenu, onSearch, onAssistant;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 5),
      child: Row(
        children: [
          IconButton(
            tooltip: '面板菜单',
            icon: const Icon(Icons.menu_rounded),
            onPressed: onMenu,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '小花手帐',
                  style: _type(
                    context,
                    21,
                    weight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'HANA PANELS',
                  style: _type(
                    context,
                    10,
                    color: skin.chrome.purpleInk,
                  ).copyWith(letterSpacing: 2.3),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '搜索手帐',
            icon: const Icon(Icons.search_rounded),
            onPressed: onSearch,
          ),
          // This is the native assistant action, not an unread-notification badge.
          IconButton(
            tooltip: '小助手',
            icon: const Icon(Icons.auto_awesome_outlined),
            onPressed: onAssistant,
          ),
        ],
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final artWidth = math.min(315.0, box.maxWidth * .69);
        final artHeight = artWidth * 337 / 710;
        return Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      skin.chrome.desk,
                      skin.chrome.desk,
                      Color.lerp(skin.chrome.desk, skin.project, .68)!,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(HanaSkin.radius),
                ),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              width: math.min(128, box.maxWidth * .31),
              child: const Opacity(
                opacity: .68,
                child: ClipPath(
                  clipper: _HeroArtClip(blossom: true),
                  child: _Art('hana-blossom'),
                ),
              ),
            ),
            Positioned(
              bottom: 1,
              right: 0,
              width: artWidth,
              child: const ClipPath(
                clipper: _HeroArtClip(),
                child: _Art('hana-welcome'),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(15, 22, 12, artHeight - 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '今天，\n慢慢来，也在向前走。♡',
                    key: const ValueKey('hana-welcome-title'),
                    style: _type(
                      context,
                      22,
                      weight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    '把工作、思考和喜欢的生活，都放在这里。',
                    style: _type(context, 13, color: skin.chrome.muted),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

// These two collage cutouts share a few edge pixels from the source artwork.
// Keep each subject intact without drawing the other subject a second time.
class _HeroArtClip extends CustomClipper<Path> {
  const _HeroArtClip({this.blossom = false});
  final bool blossom;

  @override
  Path getClip(Size size) {
    final Size(:width, :height) = size;
    final path = Path()..moveTo(0, 0);
    if (blossom) {
      return path
        ..lineTo(width, 0)
        ..lineTo(width, height)
        ..lineTo(width * .41, height)
        ..lineTo(width * .41, height * .72)
        ..lineTo(0, height * .72)
        ..close();
    }
    return path
      ..lineTo(width * .82, 0)
      ..lineTo(width * .82, height * .24)
      ..lineTo(width, height * .24)
      ..lineTo(width, height)
      ..lineTo(0, height)
      ..close();
  }

  @override
  bool shouldReclip(_HeroArtClip oldClipper) => blossom != oldClipper.blossom;
}

class _Art extends StatelessWidget {
  const _Art(this.name);
  final String name;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/art/$name.webp',
    excludeFromSemantics: true,
    fit: BoxFit.contain,
  );
}

class _Pair extends StatelessWidget {
  const _Pair({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (children.length == 1) return children.single;
      final scaled = MediaQuery.textScalerOf(context).scale(16);
      if (box.maxWidth < 284 || scaled > 22) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            children.first,
            const SizedBox(height: HanaSkin.gap),
            children.last,
          ],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: children.first),
            const SizedBox(width: HanaSkin.gap),
            Expanded(child: children.last),
          ],
        ),
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.name,
    required this.color,
    required this.onTap,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.minHeight = 0,
  });
  final String name;
  final Color color;
  final VoidCallback onTap;
  final Widget child;
  final EdgeInsets padding;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    final radius = BorderRadius.circular(HanaSkin.radius);
    return Semantics(
      button: true,
      child: Material(
        key: ValueKey('hana-tile-$name'),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: skin.chrome.line),
        ),
        color: color,
        elevation: skin.dark ? 0 : 1,
        shadowColor: const Color(0x25745F89),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

class _TileHeading extends StatelessWidget {
  const _TileHeading({
    required this.card,
    required this.icon,
    this.compact = false,
    this.iconColor,
  });
  final PanelCard card;
  final IconData icon;
  final bool compact;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: compact ? 21 : 27,
              color: iconColor ?? skin.chrome.purpleInk,
            ),
            SizedBox(width: compact ? 5 : 9),
            Flexible(
              child: Text(
                card.name,
                style: _type(
                  context,
                  compact ? 15 : 20,
                  weight: FontWeight.w700,
                  height: 1.25,
                ),
              ),
            ),
            const SizedBox(width: 1),
            Icon(
              Icons.chevron_right_rounded,
              size: compact ? 16 : 19,
              color: skin.chrome.muted,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          card.desc,
          style: _type(context, compact ? 12 : 13, color: skin.chrome.muted),
        ),
      ],
    );
  }
}

class _ProjectTile extends StatelessWidget {
  const _ProjectTile({
    required this.card,
    required this.data,
    required this.onTap,
  });
  final PanelCard card;
  final HanaProjects? data;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    final data = this.data;
    return _Tile(
      name: card.name,
      color: skin.project,
      onTap: onTap,
      minHeight: 170,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _TileHeading(card: card, icon: Icons.folder_outlined),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                flex: 48,
                child: data == null
                    ? const Align(
                        alignment: Alignment.centerLeft,
                        child: _Pill('查看项目'),
                      )
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          color: skin.chrome.card.withValues(alpha: .63),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Column(
                            children: [
                              _Metric(
                                icon: Icons.check_circle_outline_rounded,
                                label: '进行中项目',
                                value: data.active,
                              ),
                              if (data.pending != null)
                                _Metric(
                                  icon: Icons.schedule_rounded,
                                  label: '待办任务',
                                  value: data.pending!,
                                ),
                              if (data.working != null)
                                _Metric(
                                  icon: Icons.event_note_outlined,
                                  label: '推进中任务',
                                  value: data.working!,
                                  divider: false,
                                ),
                            ],
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              const Expanded(flex: 52, child: _Art('hana-project')),
            ],
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.label,
    required this.value,
    this.divider = true,
  });
  final IconData icon;
  final String label;
  final int value;
  final bool divider;
  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: divider
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: skin.chrome.line)),
            )
          : null,
      child: Row(
        children: [
          Icon(icon, color: skin.chrome.purpleInk, size: 13),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              label,
              style: _type(context, 11.5, color: skin.chrome.muted),
            ),
          ),
          const SizedBox(width: 3),
          Text('$value', style: _type(context, 13, weight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _StockTile extends StatelessWidget {
  const _StockTile({
    required this.card,
    required this.data,
    required this.onTap,
  });
  final PanelCard card;
  final HanaStock? data;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    final pct = data?.dayPct;
    final trend = data?.turnover ?? const <double>[];
    return _Tile(
      name: card.name,
      color: skin.stock,
      onTap: onTap,
      minHeight: 156,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _TileHeading(
            card: card,
            icon: Icons.bar_chart_rounded,
            compact: true,
            iconColor: skin.positive,
          ),
          const SizedBox(height: 10),
          if (pct != null) ...[
            Text('今日盈亏', style: _type(context, 11, color: skin.chrome.muted)),
            Text(
              '${pct > 0 ? '+' : ''}${pct.toStringAsFixed(2)}%',
              style: _type(
                context,
                19,
                weight: FontWeight.w700,
                color: pct < 0 ? skin.negative : skin.positive,
              ),
            ),
          ],
          if (trend.length > 1) ...[
            Text(
              '两市成交额走势',
              style: _type(context, 11, color: skin.chrome.muted),
            ),
            const SizedBox(height: 3),
            SizedBox(
              height: 26,
              width: double.infinity,
              child: CustomPaint(
                painter: _TurnoverPainter(trend, skin.positive),
              ),
            ),
          ] else if (pct == null)
            const _Pill('查看行情'),
        ],
      ),
    );
  }
}

class _TurnoverPainter extends CustomPainter {
  const _TurnoverPainter(this.points, this.color);
  final List<double> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final min = points.reduce(math.min);
    final max = points.reduce(math.max);
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final x = 1 + (size.width - 2) * i / (points.length - 1);
      final y =
          (size.height - 3) *
              (max == min ? .5 : 1 - (points[i] - min) / (max - min)) +
          1;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final fill = Path.from(path)
      ..lineTo(size.width - 1, size.height)
      ..lineTo(1, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .22), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_TurnoverPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.color != color;
}

class _EngineerTile extends StatelessWidget {
  const _EngineerTile({
    required this.card,
    required this.data,
    required this.onTap,
  });
  final PanelCard card;
  final HanaEngineer? data;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    final data = this.data;
    return _Tile(
      name: card.name,
      color: skin.engineer,
      onTap: onTap,
      minHeight: 156,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _TileHeading(card: card, icon: Icons.science_outlined, compact: true),
          const SizedBox(height: 7),
          if (data == null)
            const _Pill('查看档案')
          else ...[
            if (data.reports != null)
              _Metric(
                icon: Icons.description_outlined,
                label: '工程报告',
                value: data.reports!,
              ),
            if (data.cases != null)
              _Metric(
                icon: Icons.fact_check_outlined,
                label: '制程案例',
                value: data.cases!,
              ),
            if (data.learning != null)
              _Metric(
                icon: Icons.menu_book_outlined,
                label: '学习笔记',
                value: data.learning!,
                divider: false,
              ),
          ],
        ],
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.card,
    required this.data,
    required this.onTap,
  });
  final PanelCard card;
  final HanaPhotos? data;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    return _Tile(
      name: card.name,
      color: skin.photos,
      onTap: onTap,
      minHeight: 132,
      child: Row(
        children: [
          Expanded(
            flex: 53,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _TileHeading(card: card, icon: Icons.image_outlined),
                if (data != null) ...[
                  const SizedBox(height: 7),
                  _Pill('${data!.total} 张照片'),
                ],
              ],
            ),
          ),
          Expanded(
            flex: 47,
            child: _Collage(thumbnails: data?.thumbnails ?? const []),
          ),
        ],
      ),
    );
  }
}

class _Collage extends StatelessWidget {
  const _Collage({required this.thumbnails});
  final List<String> thumbnails;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    if (thumbnails.isEmpty) {
      // Existing decorative artwork, not a substitute for real photo data.
      return Image.asset(
        'assets/art/photo.png',
        fit: BoxFit.contain,
        height: 86,
        excludeFromSemantics: true,
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final w = math.min(92.0, box.maxWidth * .54);
        Widget frame(
          int index,
          Alignment alignment,
          double rotation,
          double width,
        ) => Align(
          alignment: alignment,
          child: Transform.rotate(
            angle: rotation,
            child: Container(
              width: width,
              height: width * 1.07,
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 9),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                color: skin.chrome.card,
                border: Border.all(color: skin.chrome.line),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x24745F89),
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Image.network(
                thumbnails[index],
                fit: BoxFit.cover,
                cacheWidth: 256,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => ColoredBox(
                  color: skin.project,
                  child: Icon(
                    Icons.image_outlined,
                    color: skin.chrome.purpleInk,
                    size: 16,
                  ),
                ),
              ),
            ),
          ),
        );
        return SizedBox(
          height: math.max(86, w * 1.34),
          child: Stack(
            children: [
              if (thumbnails.length > 2)
                frame(2, const Alignment(.91, .66), .14, w * .84),
              frame(0, const Alignment(.08, -.8), -.07, w),
              if (thumbnails.length > 1)
                frame(1, const Alignment(-.89, .9), -.14, w * .89),
            ],
          ),
        );
      },
    );
  }
}

class _PhotographyTile extends StatelessWidget {
  const _PhotographyTile({
    required this.card,
    required this.data,
    required this.onTap,
  });
  final PanelCard card;
  final HanaPhotography? data;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    final photos = data?.photos;
    final categories = data?.categories;
    final plans = data?.plans;
    return _Tile(
      name: card.name,
      color: skin.notes,
      onTap: onTap,
      minHeight: 126,
      child: Row(
        children: [
          Expanded(
            flex: 68,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _TileHeading(card: card, icon: Icons.photo_camera_outlined),
                const SizedBox(height: 9),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    if (photos != null)
                      _Pill('相片 $photos')
                    else
                      const _Pill('构图技巧'),
                    if (categories != null)
                      _Pill('分类 $categories')
                    else
                      const _Pill('光影记录'),
                    if (plans != null)
                      _Pill('拍摄计划 $plans')
                    else
                      const _Pill('拍摄灵感'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 3),
          const Expanded(flex: 32, child: _Art('hana-camera')),
        ],
      ),
    );
  }
}

class _TodoTile extends StatelessWidget {
  const _TodoTile({required this.summary, required this.onTap});
  final TodoSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    final items = summary.items;
    final shown = items.take(3).toList();
    final rest = summary.count - shown.length;
    return _Tile(
      name: '待办',
      color: Color.lerp(skin.chrome.card, skin.project, skin.dark ? .5 : .4)!,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.checklist_rounded,
                size: 23,
                color: skin.chrome.purpleInk,
              ),
              const SizedBox(width: 8),
              Text(
                '待办',
                style: _type(context, 19, weight: FontWeight.w700, height: 1.2),
              ),
              const SizedBox(width: 8),
              if (summary.overdue > 0)
                _Badge('逾期 ' + summary.overdue.toString(), skin.negative)
              else if (summary.count > 0)
                _Badge(summary.count.toString() + ' 件', skin.chrome.purpleInk),
              const Spacer(),
              Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: skin.chrome.muted,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Text(
              '今天没有到期的事，慢慢来。',
              style: _type(context, 13, color: skin.chrome.muted),
            )
          else ...[
            for (final item in shown) ...[
              _TodoRow(item: item),
              if (item != shown.last) const SizedBox(height: 7),
            ],
            if (rest > 0) ...[
              const SizedBox(height: 7),
              Text(
                '还有 ' + rest.toString() + ' 条',
                style: _type(context, 12, color: skin.chrome.muted),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _TodoRow extends StatelessWidget {
  const _TodoRow({required this.item, this.lines = 1});
  final TodoItem item;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    final tone = item.overdue
        ? skin.negative
        : (item.today ? skin.chrome.purpleInk : skin.chrome.muted);
    final when = _todoWhen(item);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            item.text,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: _type(context, 14, height: 1.35),
          ),
        ),
        if (when.isNotEmpty) ...[
          const SizedBox(width: 8),
          Text(when, style: _type(context, 11, color: tone, height: 1.5)),
        ],
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, this.tone);
  final String label;
  final Color tone;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: tone.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Text(label, style: _type(context, 11, color: tone)),
    ),
  );
}

String _todoWhen(TodoItem item) {
  if (item.overdue) return '逾期';
  if (item.today) return '今天';
  final date = item.dueDate;
  if (date != null) {
    final parts = date.split('-');
    if (parts.length == 3) return parts[1] + '-' + parts[2];
    return date;
  }
  return item.due;
}

/// 点开待办卡后的那张纸：摊开全部没画掉的，底部一键叫小助手来排。
class TodoSheet extends StatelessWidget {
  const TodoSheet({super.key, required this.summary});
  final TodoSummary? summary;

  static Future<bool?> show(BuildContext context, TodoSummary? summary) =>
      showModalBottomSheet<bool>(
        context: context,
        backgroundColor: HanaSkin.of(context).chrome.card,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => TodoSheet(summary: summary),
      );

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    final data = summary;
    final items = data?.items ?? const <TodoItem>[];
    final count = data?.count ?? items.length;
    final overdue = data?.overdue ?? 0;
    final today = data?.today ?? 0;
    final meta = <String>[
      if (count > 0) '共 ' + count.toString() + ' 件',
      if (overdue > 0) '逾期 ' + overdue.toString(),
      if (today > 0) '今天 ' + today.toString(),
    ].join(' · ');
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .72,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.checklist_rounded,
                    size: 22,
                    color: skin.chrome.purpleInk,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    '待办',
                    style: _type(context, 20, weight: FontWeight.w700),
                  ),
                ],
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(meta, style: _type(context, 12, color: skin.chrome.muted)),
              ],
              const SizedBox(height: 10),
              Flexible(
                child: items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 26),
                        child: Column(
                          children: [
                            Icon(
                              Icons.wb_sunny_outlined,
                              size: 30,
                              color: skin.chrome.muted,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '今天没有到期的事，慢慢来。',
                              style: _type(
                                context,
                                14,
                                color: skin.chrome.muted,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 14),
                        itemBuilder: (_, i) =>
                            _TodoRow(item: items[i], lines: 2),
                      ),
              ),
              const SizedBox(height: 12),
              Text(
                '在小助手里说「记一条待办：周五交报告」，我会记下到期日。',
                style: _type(context, 12, color: skin.chrome.muted),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => Navigator.of(context).pop(true),
                  style: FilledButton.styleFrom(
                    backgroundColor: skin.chrome.purpleInk,
                    foregroundColor: skin.chrome.card,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  icon: const Icon(Icons.auto_awesome, size: 18),
                  label: const Text('让小助手帮我排'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExtraTile extends StatelessWidget {
  const _ExtraTile({required this.card, required this.onTap});
  final PanelCard card;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => _Tile(
    name: card.name,
    color: HanaSkin.of(context).photos,
    onTap: onTap,
    child: _TileHeading(
      card: card,
      icon: Icons.dashboard_outlined,
      compact: true,
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill(this.label);
  final String label;
  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: skin.chrome.purpleSoft,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          label,
          style: _type(context, 11, color: skin.chrome.purpleInk),
        ),
      ),
    );
  }
}

class _Offline extends StatelessWidget {
  const _Offline({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;
  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: skin.photos,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: skin.chrome.line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_outlined, size: 19),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '连不上手帐服务',
                    style: _type(context, 13, weight: FontWeight.w600),
                  ),
                  Text(
                    message,
                    style: _type(context, 12, color: skin.chrome.muted),
                  ),
                ],
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}
