import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/features/records/data/records_repository.dart';

import '../../helpers/fakes.dart';

Map<String, dynamic> recordJson({
  String id = '9',
  int type = 1,
  Map<String, dynamic> overrides = const {},
}) =>
    {
      'id': id,
      'memberId': '1',
      'type': type,
      'title': '体检',
      'occurredAt': '2026-06-01T00:00:00.000Z',
      'facility': '市一院',
      'department': null,
      'doctor': null,
      'diagnosis': null,
      'notes': null,
      'source': 2,
      'status': 2,
      'extra': null,
      'items': [
        {
          'id': '11',
          'metricId': '1',
          'name': '血红蛋白',
          'valueNum': 100,
          'unit': 'g/L',
          'refMin': 115,
          'refMax': 150,
          'refText': '115–150',
          'flag': 2,
        },
      ],
      'createdAt': '2026-06-01T00:00:00.000Z',
      'updatedAt': '2026-06-01T00:00:00.000Z',
      ...overrides,
    };

void main() {
  group('RecordsRepository', () {
    test('fetchRecords 带 member_id/type 查询并解析记录与指标项', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'GET');
          expect(options.path, '/records');
          expect(options.queryParameters, {'member_id': '1', 'type': 1});
          return jsonResponse(200, {
            'code': 'OK',
            'data': [recordJson()],
          });
        },
      );
      final repository = RecordsRepository(apiClient: client);

      final records = await repository.fetchRecords('1', type: 1);

      expect(records, hasLength(1));
      expect(records.single.id, '9');
      expect(records.single.type, 1);
      expect(records.single.facility, '市一院');
      expect(records.single.items.single.valueNum, 100);
      expect(records.single.items.single.flag, 2);
      expect(records.single.items.single.isAbnormal, isTrue);
    });

    test('createRecord 提交约定字段并省略空值', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'POST');
          expect(options.path, '/records');
          final request = jsonDecode(body!) as Map<String, dynamic>;
          expect(request, {
            'member_id': '1',
            'type': 1,
            'occurredAt': '2026-06-01',
            'title': '体检',
            'items': [
              {'metricId': '1', 'valueNum': 100},
            ],
          });
          return jsonResponse(201, {'code': 'OK', 'data': recordJson()});
        },
      );
      final repository = RecordsRepository(apiClient: client);

      final created = await repository.createRecord(
        memberId: '1',
        type: 1,
        title: '体检',
        occurredAt: '2026-06-01',
        notes: '  ',
        items: [
          {'metricId': '1', 'valueNum': 100},
        ],
      );

      expect(created.id, '9');
    });

    test('createRecord 传 source 时提交识别来源', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'POST');
          expect(options.path, '/records');
          final request = jsonDecode(body!) as Map<String, dynamic>;
          expect(request['source'], 1);
          expect(request['type'], 1);
          return jsonResponse(201, {
            'code': 'OK',
            'data': recordJson(overrides: {'source': 1}),
          });
        },
      );
      final repository = RecordsRepository(apiClient: client);

      final created = await repository.createRecord(
        memberId: '1',
        type: 1,
        occurredAt: '2026-06-01',
        source: 1,
        items: [
          {'name': '血红蛋白', 'valueNum': 100},
        ],
      );

      expect(created.source, 1);
    });

    test('updateRecord 透传更新字段与显式 null 清空', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          expect(options.method, 'PUT');
          expect(options.path, '/records/9');
          final request = jsonDecode(body!) as Map<String, dynamic>;
          expect(request, {'notes': null, 'extra': {'fee': '120'}});
          return jsonResponse(200, {
            'code': 'OK',
            'data': recordJson(type: 2, overrides: {'extra': {'fee': '120'}}),
          });
        },
      );
      final repository = RecordsRepository(apiClient: client);

      final updated = await repository.updateRecord('9', {
        'notes': null,
        'extra': {'fee': '120'},
      });

      expect(updated.extra, {'fee': '120'});
    });

    test('deleteRecord / addRecordItem / confirmRecord 路径与解析', () async {
      var step = 0;
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          step++;
          if (step == 1) {
            expect(options.method, 'DELETE');
            expect(options.path, '/records/9');
            return jsonResponse(200, {
              'code': 'OK',
              'data': {'deleted': true},
            });
          }
          if (step == 2) {
            expect(options.method, 'POST');
            expect(options.path, '/records/9/items');
            expect(jsonDecode(body!), {'name': '追加项', 'valueNum': 3});
            return jsonResponse(201, {
              'code': 'OK',
              'data': {'id': '12', 'name': '追加项', 'valueNum': 3, 'flag': 0},
            });
          }
          expect(options.method, 'POST');
          expect(options.path, '/records/9/confirm');
          return jsonResponse(200, {
            'code': 'OK',
            'data': recordJson(overrides: {'status': 2}),
          });
        },
      );
      final repository = RecordsRepository(apiClient: client);

      await repository.deleteRecord('9');
      final item = await repository.addRecordItem('9', {
        'name': '追加项',
        'valueNum': 3,
      });
      expect(item.name, '追加项');
      expect(item.flag, 0);
      final confirmed = await repository.confirmRecord('9');
      expect(confirmed.status, 2);
    });

    test('后端错误码映射为 ApiException', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) => jsonResponse(403, {
          'code': 'FAMILY_FORBIDDEN',
          'message': '无权访问该记录',
        }),
      );
      final repository = RecordsRepository(apiClient: client);

      await expectLater(
        repository.fetchRecord('9'),
        throwsA(
          isA<Object>().having(
            (e) => (e as dynamic).code as String,
            'code',
            'FAMILY_FORBIDDEN',
          ),
        ),
      );
    });
  });
}
