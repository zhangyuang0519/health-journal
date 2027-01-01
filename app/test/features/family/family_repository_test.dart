import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/features/family/data/family_repository.dart';

import '../../helpers/fakes.dart';

void main() {
  group('FamilyRepository', () {
    test('fetchCurrent / fetchUsers 解析家庭信息与账号列表', () async {
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          if (options.method == 'GET' &&
              options.path == '/families/current') {
            return jsonResponse(200, {
              'code': 'OK',
              'data': {
                'id': '5',
                'name': '王奶奶的家',
                'myRole': 1,
                'inviteCode': '123456',
                'inviteCodeExpiresAt': '2027-01-08T00:00:00.000Z',
                'dissolveRequestedAt': null,
                'dissolveScheduledAt': null,
                'userCount': 2,
                'memberCount': 3,
                'maxUsers': 5,
                'maxMembers': 8,
                'createdAt': '2026-12-31T00:00:00.000Z',
              },
            });
          }
          if (options.method == 'GET' &&
              options.path == '/families/current/users') {
            return jsonResponse(200, {
              'code': 'OK',
              'data': [
                {
                  'userId': '1',
                  'nickname': '用户8569',
                  'phoneMasked': '138****8569',
                  'role': 1,
                  'isSelf': true,
                  'joinedAt': '2026-12-31T00:00:00.000Z',
                },
                {
                  'userId': '2',
                  'nickname': '用户8000',
                  'phoneMasked': '139****8000',
                  'role': 2,
                  'isSelf': false,
                  'joinedAt': '2027-01-01T00:00:00.000Z',
                },
              ],
            });
          }
          return jsonResponse(404, {'code': 'NOT_FOUND', 'message': 'not found'});
        },
      );
      final repository = FamilyRepository(apiClient: client);

      final family = await repository.fetchCurrent();
      expect(family.id, '5');
      expect(family.name, '王奶奶的家');
      expect(family.isOwner, isTrue);
      expect(family.myRoleLabel, '所有者');
      expect(family.inviteCode, '123456');
      expect(family.hasPendingDissolve, isFalse);
      expect(family.userCount, 2);
      expect(family.memberCount, 3);

      final users = await repository.fetchUsers();
      expect(users, hasLength(2));
      expect(users[0].displayName, '用户8569');
      expect(users[0].isSelf, isTrue);
      expect(users[0].isOwner, isTrue);
      expect(users[0].phoneMasked, '138****8569');
      expect(users[1].roleLabel, '管理者');
      expect(users[1].isSelf, isFalse);
    });

    test('生成/重置邀请码、加入、移除、转让、解散/取消的请求路径与参数正确', () async {
      final calls = <String>[];
      final bodies = <String, String?>{};
      final client = createTestApiClient(
        tokenStorage: FakeTokenStorage(),
        onSessionExpired: () async {},
        handler: (options, body) {
          calls.add('${options.method} ${options.path}');
          bodies['${options.method} ${options.path}'] = body;
          return jsonResponse(200, {
            'code': 'OK',
            'data': {'ok': true},
          });
        },
      );
      final repository = FamilyRepository(apiClient: client);

      await repository.generateInviteCode();
      await repository.joinFamily('123456');
      await repository.removeUser('2');
      await repository.transferOwner('2');
      await repository.requestDissolve();
      await repository.cancelDissolve();

      expect(calls, [
        'POST /families/current/invite-code',
        'POST /families/join',
        'DELETE /families/current/users/2',
        'POST /families/current/transfer',
        'POST /families/current/dissolve',
        'POST /families/current/dissolve/cancel',
      ]);
      expect(jsonDecode(bodies['POST /families/join']!), {
        'inviteCode': '123456',
      });
      expect(jsonDecode(bodies['POST /families/current/transfer']!), {
        'userId': '2',
      });
    });
  });
}
