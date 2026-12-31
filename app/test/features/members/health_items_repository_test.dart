import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/features/members/data/health_items_repository.dart';

import '../../helpers/fakes.dart';

void main() {
  group('HealthItemsRepository', () {
    test('fetchHealthItems 解析列表与 detail', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'GET');
          expect(options.path, '/members/1/health-items');
          return jsonResponse(200, {
            'code': 'OK',
            'data': [
              {
                'id': '5',
                'type': 1,
                'name': '青霉素',
                'detail': {'reaction': '皮疹'},
                'status': 1,
                'notedAt': '2020-05-01',
              },
            ],
          });
        },
      );
      final repository = HealthItemsRepository(apiClient: client);

      final items = await repository.fetchHealthItems('1');

      expect(items, hasLength(1));
      expect(items.single.id, '5');
      expect(items.single.type, 1);
      expect(items.single.detail, {'reaction': '皮疹'});
      expect(items.single.notedAt, '2020-05-01');
      expect(items.single.isActive, isTrue);
      expect(items.single.detailSummary, '过敏反应：皮疹');
    });

    test('createHealthItem 提交结构化字段', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'POST');
          expect(options.path, '/members/1/health-items');
          final request = jsonDecode(body!) as Map<String, dynamic>;
          expect(request, {
            'type': 3,
            'name': '氨氯地平',
            'detail': {'dose': '5mg', 'frequency': '每日一次'},
            'status': 1,
            'notedAt': '2024-06-01',
          });
          return jsonResponse(201, {
            'code': 'OK',
            'data': {
              'id': '9',
              'type': 3,
              'name': '氨氯地平',
              'detail': {'dose': '5mg', 'frequency': '每日一次'},
              'status': 1,
              'notedAt': '2024-06-01',
            },
          });
        },
      );
      final repository = HealthItemsRepository(apiClient: client);

      final item = await repository.createHealthItem(
        '1',
        type: 3,
        name: '氨氯地平',
        detail: {'dose': '5mg', 'frequency': '每日一次'},
        notedAt: '2024-06-01',
      );

      expect(item.id, '9');
      expect(item.detail, {'dose': '5mg', 'frequency': '每日一次'});
    });

    test('updateHealthItem 传 null 清空 detail/notedAt；delete 用 DELETE', () async {
      final requests = <String>[];
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          requests.add('${options.method} ${options.path}');
          if (options.method == 'PUT') {
            final request = jsonDecode(body!) as Map<String, dynamic>;
            expect(request, {
              'type': 1,
              'name': '头孢',
              'detail': null,
              'status': 0,
              'notedAt': null,
            });
            return jsonResponse(200, {
              'code': 'OK',
              'data': {
                'id': '5',
                'type': 1,
                'name': '头孢',
                'detail': null,
                'status': 0,
                'notedAt': null,
              },
            });
          }
          return jsonResponse(200, {
            'code': 'OK',
            'data': {'deleted': true},
          });
        },
      );
      final repository = HealthItemsRepository(apiClient: client);

      final updated = await repository.updateHealthItem(
        '1',
        '5',
        type: 1,
        name: '头孢',
        detail: null,
        status: 0,
        notedAt: null,
      );
      expect(updated.detail, isNull);
      expect(updated.isActive, isFalse);
      await repository.deleteHealthItem('1', '5');

      expect(requests, [
        'PUT /members/1/health-items/5',
        'DELETE /members/1/health-items/5',
      ]);
    });

    test('后端 404 映射为 ApiException HEALTH_ITEM_NOT_FOUND', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) => jsonResponse(404, {
          'code': 'HEALTH_ITEM_NOT_FOUND',
          'message': '健康档案项不存在',
          'statusCode': 404,
        }),
      );
      final repository = HealthItemsRepository(apiClient: client);

      await expectLater(
        repository.updateHealthItem(
          '1',
          '99',
          type: 1,
          name: 'x',
          status: 1,
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'HEALTH_ITEM_NOT_FOUND'),
        ),
      );
    });
  });
}
