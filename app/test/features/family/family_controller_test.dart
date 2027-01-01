import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/features/family/application/family_controller.dart';
import 'package:health_journal/features/family/domain/family_models.dart';

import '../../helpers/fakes.dart';

const _family = FamilyInfo(
  id: '5',
  name: '王奶奶的家',
  myRole: FamilyRoles.owner,
  userCount: 2,
  memberCount: 1,
);

const _users = [
  FamilyUser(
    userId: '1',
    nickname: '用户8569',
    role: FamilyRoles.owner,
    isSelf: true,
  ),
  FamilyUser(
    userId: '2',
    nickname: '用户8000',
    role: FamilyRoles.manager,
    isSelf: false,
  ),
];

void main() {
  group('FamilyController', () {
    test('load 加载家庭信息与账号列表', () async {
      final repo = FakeFamilyRepository()
        ..family = _family
        ..users = [..._users];
      final controller = FamilyController(repository: repo, autoLoad: false);
      addTearDown(controller.dispose);

      await controller.load();

      expect(controller.state.loaded, isTrue);
      expect(controller.state.error, isNull);
      expect(controller.state.family?.name, '王奶奶的家');
      expect(controller.state.users, hasLength(2));
    });

    test('load 失败记录错误信息', () async {
      final repo = FakeFamilyRepository()
        ..fetchError = const ApiException(
          code: 'NETWORK_ERROR',
          message: '网络连接失败，请检查网络后重试',
        );
      final controller = FamilyController(repository: repo, autoLoad: false);
      addTearDown(controller.dispose);

      await controller.load();

      expect(controller.state.loaded, isTrue);
      expect(controller.state.error, '网络连接失败，请检查网络后重试');
    });

    test('各写操作成功后刷新状态；失败返回错误提示且不抛异常', () async {
      final repo = FakeFamilyRepository()
        ..family = _family
        ..users = [..._users];
      final controller = FamilyController(repository: repo, autoLoad: false);
      addTearDown(controller.dispose);
      await controller.load();

      expect(await controller.generateInviteCode(), isNull);
      expect(controller.state.family?.inviteCode, '246810');
      expect(repo.fetchCurrentCalls, 2);

      expect(await controller.joinFamily('123456'), isNull);
      expect(repo.joinedCodes, ['123456']);

      expect(await controller.removeUser('2'), isNull);
      expect(repo.removedUserIds, ['2']);
      expect(
        controller.state.users.map((u) => u.userId),
        ['1'],
      );

      expect(await controller.requestDissolve(), isNull);
      expect(controller.state.family?.hasPendingDissolve, isTrue);
      expect(await controller.cancelDissolve(), isNull);
      expect(controller.state.family?.hasPendingDissolve, isFalse);

      repo.actionError = const ApiException(
        code: 'FAMILY_OWNER_REQUIRED',
        message: '仅家庭所有者可执行此操作',
      );
      expect(await controller.transferOwner('2'), '仅家庭所有者可执行此操作');
      expect(await controller.generateInviteCode(), '仅家庭所有者可执行此操作');

      repo.actionError = StateError('boom');
      expect(await controller.cancelDissolve(), '操作失败，请稍后重试');
    });
  });
}
