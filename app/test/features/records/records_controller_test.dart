import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/features/records/application/records_controller.dart';
import 'package:health_journal/features/records/domain/record.dart';

import '../../helpers/fakes.dart';

HealthRecord rec(
  String id,
  int type,
  String occurredAt, {
  String? title,
}) =>
    HealthRecord(
      id: id,
      memberId: 'm1',
      type: type,
      title: title,
      occurredAt: DateTime.parse(occurredAt),
    );

void main() {
  group('RecordsController', () {
    test('load 拉取并按发生时间倒序排序（同时间按 id 倒序）', () async {
      final repo = FakeRecordsRepository()
        ..seed('m1', [
          rec('10', 2, '2026-05-01T00:00:00.000Z'),
          rec('11', 1, '2026-06-01T00:00:00.000Z'),
          rec('12', 4, '2026-05-01T00:00:00.000Z'),
        ]);
      final controller = RecordsController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);

      await controller.load();

      expect(controller.state.loaded, isTrue);
      expect(controller.state.records.map((r) => r.id), ['11', '12', '10']);
      expect(repo.fetchCalls, 1);
    });

    test('load 失败记录错误信息', () async {
      final repo = FakeRecordsRepository()
        ..fetchError = const ApiException(
          code: 'NETWORK_ERROR',
          message: '网络连接失败，请检查网络后重试',
        );
      final controller = RecordsController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);

      await controller.load();

      expect(controller.state.error, '网络连接失败，请检查网络后重试');
      expect(controller.state.records, isEmpty);
    });

    test('create 插入并排序，update 替换，delete 移除', () async {
      final repo = FakeRecordsRepository();
      final controller = RecordsController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.load();

      final created = await controller.create(
        type: 2,
        occurredAt: '2026-06-01',
        facility: '市一院',
        department: '心内科',
      );
      await controller.create(
        type: 4,
        occurredAt: '2026-06-02',
        items: [
          {'name': '体重', 'valueNum': 60, 'unit': 'kg'},
        ],
      );
      expect(controller.state.records.map((r) => r.type), [4, 2]);

      await controller.update(created.id, {
        'facility': '市二院',
        'notes': '复查',
      });
      final updated = controller.state.records.firstWhere(
        (r) => r.id == created.id,
      );
      expect(updated.facility, '市二院');
      expect(updated.notes, '复查');
      expect(repo.updateCalls.single['recordId'], created.id);

      await controller.delete(created.id);
      expect(controller.state.records.map((r) => r.type), [4]);
      expect(repo.deleteCalls.single, created.id);
    });

    test('create 失败抛出异常且不修改列表', () async {
      final repo = FakeRecordsRepository()
        ..createError = const ApiException(
          code: 'RECORD_INVALID_TIME',
          message: '时间格式不正确',
        );
      final controller = RecordsController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.load();

      await expectLater(
        controller.create(type: 2, occurredAt: 'bad'),
        throwsA(isA<ApiException>()),
      );
      expect(controller.state.records, isEmpty);
    });
  });
}
