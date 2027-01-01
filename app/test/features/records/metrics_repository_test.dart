import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/features/records/data/metrics_repository.dart';

import '../../helpers/fakes.dart';

void main() {
  group('MetricsRepository', () {
    test('searchMetrics 传递 q 与 limit 并解析指标与参考范围', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'GET');
          expect(options.path, '/metrics');
          expect(options.queryParameters, {'q': '血糖', 'limit': 15});
          return jsonResponse(200, {
            'code': 'OK',
            'data': [
              {
                'id': '1',
                'code': 'GLU',
                'name': '空腹血糖',
                'aliases': ['血糖'],
                'category': '血糖',
                'defaultUnit': 'mmol/L',
                'conversions': {'mmol/L': 1, 'mg/dL': 0.0555},
                'isTrendable': true,
                'refRules': [
                  {
                    'sex': 'all',
                    'ageMin': 18,
                    'ageMax': 150,
                    'min': 3.9,
                    'max': 6.1,
                    'text': '3.9–6.1',
                  },
                ],
              },
            ],
          });
        },
      );
      final repository = MetricsRepository(apiClient: client);

      final metrics = await repository.searchMetrics('血糖', limit: 15);

      expect(metrics, hasLength(1));
      expect(metrics.single.code, 'GLU');
      expect(metrics.single.aliases, ['血糖']);
      expect(metrics.single.conversions['mg/dL'], 0.0555);
      expect(metrics.single.refRules.single.max, 6.1);
    });

    test('searchMetrics 空查询不发送 q 参数', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.queryParameters, {'limit': 20});
          return jsonResponse(200, {'code': 'OK', 'data': []});
        },
      );
      final repository = MetricsRepository(apiClient: client);

      final metrics = await repository.searchMetrics('  ');

      expect(metrics, isEmpty);
    });

    test('findByCode 返回编码精确匹配项，找不到返回 null', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.path, '/metrics');
          return jsonResponse(200, {
            'code': 'OK',
            'data': [
              {
                'id': '1',
                'code': 'SBP',
                'name': '收缩压',
                'defaultUnit': 'mmHg',
              },
              {
                'id': '2',
                'code': 'SBP-X',
                'name': '其他',
              },
            ],
          });
        },
      );
      final repository = MetricsRepository(apiClient: client);

      final sbp = await repository.findByCode('SBP');
      expect(sbp?.id, '1');
      final missing = await repository.findByCode('NOT-EXIST');
      expect(missing, isNull);
    });
  });
}
