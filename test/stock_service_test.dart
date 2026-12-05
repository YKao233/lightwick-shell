import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:lightwick_shell/stock_service.dart';

http.Response _json(Map<String, Object?> body, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

void main() {
  test(
    'report reads UTF-8 flags and dates; links use an explicit source',
    () async {
      final service = StockService(
        MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, endsWith('/api/stocks/report'));
          expect(request.url.queryParameters, {'code': '000001'});
          return _json({
            'ok': true,
            'code': '000001',
            'name': '平安银行',
            'card': true,
            'report': true,
            'merged': false,
            'rating_date': '2026-11-28',
            'card_date_only': '20261128',
            'report_date': '20261128',
            'merged_date': '',
          });
        }),
      );
      addTearDown(service.close);
      final report = await service.report('000001');
      expect(
        (report.name, report.card, report.report, report.merged),
        ('平安银行', true, true, false),
      );
      expect(report.ratingDate, '2026-11-28');
      expect(report.mergedDate, isNull);
      final link = service.reportViewUri('000001', source: 'md');
      expect(link.path, endsWith('/api/stocks/report/view'));
      expect(link.queryParameters, {'code': '000001', 'src': 'md'});
    },
  );

  test(
    'single recalc is explicit and full recalc is a separate call',
    () async {
      final bodies = <Object?>[];
      final service = StockService(
        MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.followRedirects, isFalse);
          expect(request.url.path, endsWith('/api/stocks/recalc'));
          final body = jsonDecode(request.body) as Map;
          bodies.add(body);
          if (body.containsKey('code')) {
            return _json({
              'ok': true,
              'busy': false,
              'scope': 'one',
              'total': 1,
              'codes': ['000001'],
            });
          }
          return _json({
            'ok': true,
            'busy': false,
            'scope': 'all',
            'total': 2,
            'codes': ['000001', '600000'],
          });
        }),
      );
      addTearDown(service.close);
      await expectLater(
        service.recalcStock(' '),
        throwsA(isA<StockServiceException>()),
      );
      await expectLater(
        service.recalcStock('000001,600000'),
        throwsA(isA<StockServiceException>()),
      );
      expect(bodies, isEmpty);
      await service.recalcStock('000001');
      await service.recalcAll();
      expect(bodies, [
        {'code': '000001'},
        {},
      ]);
    },
  );

  test(
    'busy, malformed success and redirect do not trigger a second POST',
    () async {
      final replies = [
        _json({'ok': false, 'busy': true, 'label': '全部'}),
        _json({
          'ok': true,
          'busy': false,
          'scope': 'all',
          'total': 1,
          'codes': ['000001'],
        }),
        http.Response('', 307, headers: {'location': '/api/stocks/recalc'}),
      ];
      var calls = 0;
      final service = StockService(
        MockClient((request) async {
          expect(request.followRedirects, isFalse);
          return replies[calls++];
        }),
      );
      addTearDown(service.close);
      await expectLater(
        service.recalcStock('000001'),
        throwsA(
          isA<StockServiceException>().having((e) => e.busy, 'busy', true),
        ),
      );
      expect(calls, 1);
      await expectLater(
        service.recalcStock('000001'),
        throwsA(
          isA<StockServiceException>().having(
            (e) => e.message,
            'message',
            contains('回执'),
          ),
        ),
      );
      expect(calls, 2);
      await expectLater(
        service.recalcStock('000001'),
        throwsA(isA<StockServiceException>()),
      );
      expect(calls, 3);
    },
  );

  test('failed grid outcome remains readable as status', () async {
    final service = StockService(
      MockClient((request) async {
        expect(request.method, 'GET');
        return _json({
          'running': false,
          'ok': false,
          'done': 0,
          'total': 1,
          'started': 100,
          'elapsed': 5.3,
          'scope': 'one',
          'label': '示例',
          'all_codes': ['000001'],
        });
      }),
    );
    addTearDown(service.close);
    final status = await service.gridStatus();
    expect((status.running, status.ok, status.done), (false, false, 0));
    expect(status.allCodes, ['000001']);
  });

  test(
    'ratings expose queue info and batch uses only explicit deduplicated codes',
    () async {
      final service = StockService(
        MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/dashboard')) {
            expect(request.method, 'GET');
            return _json({
              'ok': true,
              'stale': [
                {'code': '000001', 'name': '平安银行'},
                {'code': '000001', 'name': '平安银行'},
                {'code': '600000', 'name': '浦发银行'},
              ],
            });
          }
          if (request.method == 'GET') {
            expect(path, endsWith('/rating-queue'));
            return _json({
              'ok': true,
              'queued': 1,
              'queue': [
                {
                  'code': '000001',
                  'name': '平安银行',
                  'times': 2,
                  'requested_at': '2026-12-03 21:00',
                },
              ],
            });
          }
          final body = jsonDecode(utf8.decode(request.bodyBytes));
          if (path.endsWith('/rating-queue-all')) {
            expect(body, {
              'codes': [
                {'code': '000001', 'name': '平安银行'},
                {'code': '600000', 'name': '浦发银行'},
              ],
            });
            return _json({
              'ok': true,
              'added': ['000001', '600000'],
              'queued': 2,
              'requested_at': '2026-12-03 21:00',
            });
          }
          expect(path, endsWith('/rating-queue'));
          expect(body, {'code': '000001', 'name': '平安银行'});
          return _json({
            'ok': true,
            'code': '000001',
            'queued': 1,
            'requested_at': '2026-12-03 21:00',
          });
        }),
      );
      addTearDown(service.close);
      final queue = await service.ratingQueue();
      expect(queue.single.times, 2);
      expect(queue.single.requestedAt, '2026-12-03 21:00');
      await expectLater(
        service.requestRatings([]),
        throwsA(isA<StockServiceException>()),
      );
      await service.requestRating('000001', '平安银行');
      await service.requestRatings(await service.staleRatings());
    },
  );

  test(
    'oversized batch is rejected locally and cannot fall back to stale scope',
    () async {
      final service = StockService(
        MockClient(
          (request) async => throw StateError('unexpected HTTP request'),
        ),
      );
      addTearDown(service.close);
      final hugeName = List.filled(23000, '股').join();
      await expectLater(
        service.requestRatings([StockTarget('000001', hugeName)]),
        throwsA(isA<StockServiceException>()),
      );
    },
  );

  test(
    'OCR uploads only raw bytes to parse and exposes missing rows read-only',
    () async {
      final png = Uint8List(64)..setAll(0, [137, 80, 78, 71, 13, 10, 26, 10]);
      var calls = 0;
      final service = StockService(
        MockClient((request) async {
          calls++;
          expect(request.method, 'POST');
          expect(request.url.path, endsWith('/holdings/parse'));
          expect(request.headers['x-wall-upload'], '1');
          expect(request.headers['content-type'], 'image/png');
          expect(request.bodyBytes, png);
          return _json({
            'ok': true,
            'rows': [
              {'code': '000001'},
            ],
            'warnings': ['成本待核对'],
            'diff': {
              'items': [
                {
                  'code': '000001',
                  'kind': 'changed',
                  'shares': 100,
                  'cost_price': 11.1,
                  'changes': [
                    {'label': '股数', 'from': 90, 'to': 100},
                  ],
                },
              ],
              'missing': [
                {'code': '600000', 'name': '浦发银行'},
              ],
            },
          });
        }),
      );
      addTearDown(service.close);
      await expectLater(
        service.previewHoldings(Uint8List(64)),
        throwsA(isA<StockServiceException>()),
      );
      expect(calls, 0);
      final preview = await service.previewHoldings(png);
      expect(preview.compared, true);
      expect(preview.rows.single.changes, ['股数：90 → 100']);
      expect(preview.missing.single.code, '600000');
      expect(preview.warnings, ['成本待核对']);
      expect(calls, 1);
    },
  );
}
