import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/features/members/application/health_items_controller.dart';
import 'package:health_journal/features/members/domain/health_item.dart';

import '../../helpers/fakes.dart';

HealthItem item(String id, int type, String name) =>
    HealthItem(id: id, type: type, name: name);

void main() {
  group('HealthItemsController', () {
    test('load 拉取并排序（类型优先，其次 id）', () async {
      final repo = FakeHealthItemsRepository()
        ..seed('m1', [item('20', 3, '用药'), item('10', 1, '过敏')]);
      final controller = HealthItemsController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);

      await controller.load();

      expect(controller.state.items.map((i) => i.id), ['10', '20']);
      expect(repo.fetchCalls, 1);
    });

    test('load 失败记录错误信息', () async {
      final repo = FakeHealthItemsRepository()
        ..fetchError = const ApiException(
          code: 'NETWORK_ERROR',
          message: '网络连接失败，请检查网络后重试',
        );
      final controller = HealthItemsController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);

      await controller.load();

      expect(controller.state.error, '网络连接失败，请检查网络后重试');
      expect(controller.state.items, isEmpty);
    });

    test('create 追加并排序，update 更新，delete 移除', () async {
      final repo = FakeHealthItemsRepository();
      final controller = HealthItemsController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.load();

      final created = await controller.create(
        type: 3,
        name: '氨氯地平',
        detail: {'dose': '5mg'},
      );
      await controller.create(type: 1, name: '青霉素');
      expect(controller.state.items.map((i) => i.type), [1, 3]);

      await controller.update(
        created.id,
        type: 3,
        name: '氨氯地平片',
        detail: {'dose': '5mg', 'frequency': '每日一次'},
        status: 0,
        notedAt: '2024-06-01',
      );
      final updated = controller.state.items.firstWhere(
        (i) => i.id == created.id,
      );
      expect(updated.name, '氨氯地平片');
      expect(updated.status, 0);
      expect(updated.detail?['frequency'], '每日一次');
      expect(repo.updateCalls.single['itemId'], created.id);

      await controller.delete(created.id);
      expect(controller.state.items.map((i) => i.name), ['青霉素']);
      expect(repo.deleteCalls.single['itemId'], created.id);
    });

    test('create 失败抛出异常且不修改列表', () async {
      final repo = FakeHealthItemsRepository()
        ..createError = const ApiException(
          code: 'HEALTH_ITEM_DETAIL_TOO_LARGE',
          message: '详情内容过长',
        );
      final controller = HealthItemsController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.load();

      await expectLater(
        controller.create(type: 1, name: '测试'),
        throwsA(isA<ApiException>()),
      );
      expect(controller.state.items, isEmpty);
    });
  });
}
