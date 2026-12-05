import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lightwick_shell/hana_data.dart';

http.Response jsonResponse(Object data) => http.Response.bytes(
  utf8.encode(jsonEncode(data)),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  test('项目数和任务数来自活跃项目，缺少的任务字段不冒充 0', () {
    Map<String, Object> project(String status, Map<String, Object> tasks) => {
      'state': {
        'project': {'status': status, 'tasks': tasks},
      },
    };
    expect(parseHanaProjects({}), isNull);
    expect(parseHanaProjects({'projects': []}), (
      active: 0,
      pending: 0,
      working: 0,
    ));
    expect(
      parseHanaProjects({
        'projects': [
          project('active', {
            'pending': ['a', 'b'],
            'inProgress': ['c'],
          }),
          project('active', {
            'pending': ['d'],
          }),
          project('paused', {
            'pending': ['ignored'],
          }),
        ],
      }),
      (active: 2, pending: 3, working: null),
    );
  });

  test('照片来自真实清单，精选和相册图补位但不重复，丢弃非法 ID', () {
    List<Object> photo(String id, int album) => [id, '', '', '', '', album];
    final value = parseHanaPhotos({
      'photos': [
        photo('gallery-1', 1),
        photo('fav', 1),
        photo('gallery-2', 2),
        photo('../no', 3),
      ],
      'picks': {
        '1': ['fav', 'missing', 'fav'],
      },
    });
    expect(value?.total, 3);
    expect(value?.thumbnails.map((url) => Uri.parse(url).pathSegments.last), [
      'fav.jpg',
      'gallery-1.jpg',
      'gallery-2.jpg',
    ]);
  });

  test('有修图相册时优先展示它的精选，再用同卷照片补足', () {
    List<Object> photo(String id, int album) => [id, '', '', '', '', album];
    final value = parseHanaPhotos({
      'albums': [
        {'id': 1, 'name': '散图', 'dir': '2025年/手机相册照片'},
        {'id': 9, 'name': '修图', 'dir': '2026年11月/修图'},
      ],
      'photos': [
        photo('work-1', 1),
        photo('edited-b', 9),
        photo('edited-a', 9),
        photo('edited-c', 9),
      ],
      'picks': {
        '1': ['work-1'],
        '9': ['edited-a', 'edited-b'],
      },
    });
    expect(value?.thumbnails.map((url) => Uri.parse(url).pathSegments.last), [
      'edited-a.jpg',
      'edited-b.jpg',
      'edited-c.jpg',
    ]);
  });

  test('用现有股票和摄影接口，未授权或不完整摘要可以为空', () async {
    final api = HanaApi(
      MockClient((request) async {
        if (request.url.path == '/api/stocks/dashboard') {
          return jsonResponse({
            'ok': true,
            'summary': {'day_pnl_pct': -1.25},
            'heat': {
              'series': [2350, 'unknown', -2, 2475],
            },
          });
        }
        if (request.url.pathSegments.last == 'notes.json') {
          return jsonResponse({'photos': 42, 'cats': 5, 'plans': 0});
        }
        return http.Response('protected', 401);
      }),
    );
    addTearDown(api.close);
    final value = await api.stock();
    expect(value?.dayPct, -1.25);
    expect(value?.turnover, [2350, 2475]);
    expect(await api.photography(), (photos: 42, categories: 5, plans: 0));
    expect(await api.projects(), isNull);
    expect(await api.engineer(), isNull);
  });

  test('全文搜索保留便笺 id，过滤非手帐站点路径', () async {
    final api = HanaApi(
      MockClient((request) async {
        expect(request.url.path, '/api/search');
        expect(request.url.queryParameters['q'], '现场');
        return jsonResponse({
          'results': [
            {
              'kind': 'note',
              'id': 'n-1',
              'title': '便笺正文',
              'date': '2026-12-01',
              'hit': '[[现场]]记录',
            },
            {
              'kind': 'report',
              'path': 'reports/工程师面板/报告.html',
              'title': '工程档案',
            },
            {
              'kind': 'report',
              'path': '//evil.invalid/reports/report.html',
              'title': 'ignore',
            },
          ],
        });
      }),
    );
    addTearDown(api.close);
    final hits = await api.search('现场');
    expect(hits.map((hit) => hit.title), ['便笺正文', '工程档案']);
    expect(hits.first.noteId, 'n-1');
    expect(hits.first.detail, '现场记录');
    expect(hits.first.date, '2026-12-01');
  });
}
