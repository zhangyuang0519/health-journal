import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/features/records/data/trend_repository.dart';

import '../../helpers/fakes.dart';

void main() {
  group('TrendRepository', () {
    test('fetchTrendMetrics 请求成员趋势指标列表并解析摘要', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'GET');
          expect(options.path, '/members/1/metrics/trends');
          return jsonResponse(200, {
            'code': 'OK',
            'data': [
              {
                'code': 'GLU',
                'name': '空腹血糖',
                'category': '血糖',
                'unit': 'mmol/L',
                'pointCount': 2,
                'latestValue': 6.77,
                'latestFlag': 1,
                'latestAt': '2026-06-01T00:00:00.000Z',
              },
            ],
          });
        },
      );
      final repository = TrendRepository(apiClient: client);

      final metrics = await repository.fetchTrendMetrics('1');

      expect(metrics, hasLength(1));
      expect(metrics.single.code, 'GLU');
      expect(metrics.single.name, '空腹血糖');
      expect(metrics.single.unit, 'mmol/L');
      expect(metrics.single.pointCount, 2);
      expect(metrics.single.latestValue, 6.77);
      expect(metrics.single.isAbnormal, isTrue);
      expect(metrics.single.latestFlagLabel, '偏高');
      expect(metrics.single.latestValueDisplay, '6.77 mmol/L');
      expect(metrics.single.latestAt, DateTime.utc(2026, 6, 1));
    });

    test('fetchSeries 请求指定指标时间序列并解析点与参考区间', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'GET');
          expect(options.path, '/members/1/metrics/GLU/series');
          return jsonResponse(200, {
            'code': 'OK',
            'data': {
              'metric': {
                'code': 'GLU',
                'name': '空腹血糖',
                'category': '血糖',
                'defaultUnit': 'mmol/L',
                'isTrendable': true,
              },
              'unit': 'mmol/L',
              'skippedPoints': 1,
              'reference': {
                'min': 3.9,
                'max': 6.1,
                'text': '3.9–6.1',
                'source': 'record',
              },
              'points': [
                {
                  'recordId': '9',
                  'recordType': 1,
                  'recordTitle': '体检',
                  'occurredAt': '2026-05-01T00:00:00.000Z',
                  'valueNum': 5.2,
                  'unit': 'mmol/L',
                  'sourceUnit': 'mmol/L',
                  'converted': false,
                  'refMin': 3.9,
                  'refMax': 6.1,
                  'refText': '3.9-6.1',
                  'flag': 0,
                },
                {
                  'recordId': '10',
                  'recordType': 4,
                  'recordTitle': null,
                  'occurredAt': '2026-06-01T00:00:00.000Z',
                  'valueNum': 6.77,
                  'unit': 'mmol/L',
                  'sourceUnit': 'mg/dL',
                  'converted': true,
                  'refMin': 3.9,
                  'refMax': 6.1,
                  'refText': '3.9-6.1',
                  'flag': 1,
                },
              ],
            },
          });
        },
      );
      final repository = TrendRepository(apiClient: client);

      final series = await repository.fetchSeries('1', 'GLU');

      expect(series.code, 'GLU');
      expect(series.name, '空腹血糖');
      expect(series.unit, 'mmol/L');
      expect(series.skippedPoints, 1);
      expect(series.hasConvertedPoints, isTrue);
      expect(series.points, hasLength(2));
      expect(series.points[0].recordId, '9');
      expect(series.points[0].valueDisplay, '5.2');
      expect(series.points[0].isAbnormal, isFalse);
      expect(series.points[1].recordType, 4);
      expect(series.points[1].converted, isTrue);
      expect(series.points[1].sourceUnit, 'mg/dL');
      expect(series.points[1].flagLabel, '偏高');
      expect(series.points[1].isAbnormal, isTrue);
      expect(series.reference, isNotNull);
      expect(series.reference!.isFromRecord, isTrue);
      expect(series.reference!.hasBand, isTrue);
      expect(series.reference!.textDisplay, '3.9–6.1');
    });
  });
}
