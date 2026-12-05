import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';
import 'viewer_page.dart';

/// 报告库：手机端的原生列表。分组可折叠，点开还是走 ViewerPage。
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  final _api = HandApi();
  HandData? _data;
  String? _error;
  final _folded = <String>{};
  final _search = TextEditingController();
  String _q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await _api.fetch();
      if (!mounted) return;
      setState(() => _data = d);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<HandGroup> _filtered() {
    final d = _data;
    if (d == null) return const [];
    if (_q.isEmpty) return d.groups;
    final q = _q.toLowerCase();
    return [
      for (final g in d.groups)
        if (g.items
            .where((it) =>
                it.title.toLowerCase().contains(q) ||
                g.name.toLowerCase().contains(q))
            .toList()
            case final list when list.isNotEmpty)
          HandGroup(name: g.name, items: list),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final skin = HomeSkin.of(context);
    final t = Tokens.of(context);
    final groups = _filtered();

    return Scaffold(
      backgroundColor: skin.desk,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, size: 20),
                    color: skin.ink,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  Text('报告库',
                      style: sansStyle(t,
                          size: 17, weight: FontWeight.w600, color: skin.ink)),
                  const Spacer(),
                  if (_data != null)
                    Text('${_data!.all.length} 篇',
                        style: sansStyle(t, size: 12, color: skin.muted)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: skin.card,
                  border: Border.all(color: skin.line),
                  borderRadius: BorderRadius.circular(R.md),
                ),
                child: Row(
                  children: [
                    Icon(Icons.search, size: 17, color: skin.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _search,
                        onChanged: (v) => setState(() => _q = v.trim()),
                        cursorColor: skin.purple,
                        style: sansStyle(t, size: 14, color: skin.ink),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: '搜索标题或分组…',
                          hintStyle: sansStyle(t, size: 14, color: skin.muted),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: _list(skin, t, groups)),
          ],
        ),
      ),
    );
  }

  Widget _list(HomeSkin skin, Tokens t, List<HandGroup> groups) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('拉不到报告列表：$_error',
              style: sansStyle(t, size: 13, color: const Color(0xFFB4523F))),
        ),
      );
    }
    if (_data == null) {
      return const Center(
        child: SizedBox(
            width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: groups.length,
      itemBuilder: (context, i) => _group(skin, t, groups[i]),
    );
  }

  Widget _group(HomeSkin skin, Tokens t, HandGroup g) {
    final folded = _folded.contains(g.name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        InkWell(
          onTap: () => setState(() {
            if (folded) {
              _folded.remove(g.name);
            } else {
              _folded.add(g.name);
            }
          }),
          child: Container(
            padding: const EdgeInsets.fromLTRB(2, 6, 2, 9),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: skin.line)),
            ),
            child: Row(
              children: [
                Text(g.name,
                    style: sansStyle(t,
                        size: 14.5,
                        weight: FontWeight.w600,
                        color: skin.ink)),
                const SizedBox(width: 8),
                Text('${g.items.length} 篇',
                    style: sansStyle(t, size: 11.5, color: skin.muted)),
                const Spacer(),
                Icon(folded ? Icons.expand_more : Icons.expand_less,
                    size: 18, color: skin.muted),
              ],
            ),
          ),
        ),
        if (!folded)
          for (final it in g.items) _row(skin, t, it),
      ],
    );
  }

  Widget _row(HomeSkin skin, Tokens t, HandItem it) {
    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ViewerPage(
          title: it.title,
          url: HandApi.urlFor(it.path),
        ),
      )),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFF4F0F8))),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: skin.purpleSoft.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(Icons.description_outlined,
                  size: 16, color: skin.purpleInk),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(it.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: sansStyle(t, size: 14, color: skin.ink)),
                  const SizedBox(height: 3),
                  Text(
                    [
                      '${it.updated.month}月${it.updated.day}日',
                      it.sizeLabel,
                    ].where((s) => s.isNotEmpty).join(' · '),
                    style: sansStyle(t, size: 11, color: skin.muted),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: skin.muted),
          ],
        ),
      ),
    );
  }
}
