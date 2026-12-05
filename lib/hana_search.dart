import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'hana_data.dart';
import 'theme.dart';

class HanaSearchPage extends StatefulWidget {
  const HanaSearchPage({super.key, required this.api, required this.reports});

  final HanaApi api;
  final List<HandItem> reports;

  @override
  State<HanaSearchPage> createState() => _HanaSearchPageState();
}

class _HanaSearchPageState extends State<HanaSearchPage> {
  final _input = TextEditingController();
  Timer? _debounce;
  int _generation = 0;
  String _query = '';
  bool _busy = false;
  bool _offline = false;
  List<HanaSearchHit> _remote = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _change(String value) {
    final query = value.trim();
    final generation = ++_generation;
    _debounce?.cancel();
    setState(() {
      _query = query;
      _busy = query.length >= 2;
      _offline = false;
      _remote = const [];
    });
    if (!_busy) return;
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final hits = await widget.api.search(query);
        if (!mounted || generation != _generation) return;
        setState(() {
          _remote = hits;
          _busy = false;
        });
      } catch (_) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _busy = false;
          _offline = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final skin = HanaSkin.of(context).chrome;
    final hits = <String, HanaSearchHit>{};
    if (_query.isNotEmpty) {
      final query = _query.toLowerCase();
      for (final report
          in widget.reports
              .where((r) => r.title.toLowerCase().contains(query))
              .take(20)) {
        hits[report.path] = HanaSearchHit(
          title: report.title,
          path: report.path,
        );
      }
      for (final hit in _remote) {
        hits[hit.noteId == null ? hit.path : 'note:${hit.noteId}'] = hit;
      }
    }
    return Scaffold(
      backgroundColor: skin.desk,
      appBar: AppBar(title: const Text('搜索手帐'), backgroundColor: skin.desk),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: TextField(
                controller: _input,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: _change,
                decoration: InputDecoration(
                  labelText: '报告标题或便笺正文',
                  hintText: '搜索报告和便笺',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _input.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除搜索',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _input.clear();
                            _change('');
                          },
                        ),
                  filled: true,
                  fillColor: skin.card,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
            if (_busy)
              LinearProgressIndicator(
                minHeight: 2,
                color: skin.purple,
                semanticsLabel: '正在搜索',
              ),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  if (_offline)
                    const ListTile(title: Text('正文搜索暂不可用，仍可查找已加载的报告标题。')),
                  if (_query.isEmpty)
                    const ListTile(title: Text('输入关键词查找报告和便笺。')),
                  if (_query.isNotEmpty && hits.isEmpty && !_busy && !_offline)
                    ListTile(
                      title: Text(
                        _query.length == 1 ? '再输入一个字可搜索正文。' : '没找到相关手帐。',
                      ),
                    ),
                  for (final hit in hits.values)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      leading: Icon(
                        hit.noteId != null
                            ? Icons.sticky_note_2_outlined
                            : Icons.description_outlined,
                        color: skin.purpleInk,
                      ),
                      title: Text(
                        hit.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: hit.detail.isEmpty
                          ? null
                          : Text(
                              hit.detail,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).pop(hit),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
