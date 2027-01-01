import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:health_journal/app/app.dart';
import 'package:health_journal/core/storage/local_store.dart';
import 'package:health_journal/core/storage/storage_providers.dart';
import 'package:health_journal/features/auth/application/consent_versions.dart';
import 'package:health_journal/features/auth/data/auth_repository.dart';
import 'package:health_journal/features/auth/domain/auth_models.dart';
import 'package:health_journal/features/family/data/family_repository.dart';
import 'package:health_journal/features/family/domain/family_models.dart';
import 'package:health_journal/features/members/data/members_repository.dart';
import 'package:health_journal/features/members/domain/member.dart';

import '../../helpers/fakes.dart';

class FamilyTestHarness {
  FamilyTestHarness(this.familyRepo, this.membersRepo);

  final FakeFamilyRepository familyRepo;
  final FakeMembersRepository membersRepo;
}

Future<void> scrollToKey(WidgetTester tester, Key key) async {
  await tester.drag(find.byType(ListView), const Offset(0, 800));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.byKey(key),
    150,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

Future<FamilyTestHarness> pumpFamilyApp(
  WidgetTester tester, {
  required FamilyInfo family,
  required List<FamilyUser> users,
}) async {
  final localStore = InMemoryLocalStore();
  final tokenStorage = FakeTokenStorage(
    accessToken: 'access-1',
    refreshToken: 'refresh-1',
  );
  final authRepository = FakeAuthRepository()
    ..me = const AppUser(
      id: '1',
      nickname: '测试用户',
      currentMemberId: '1',
    );
  final membersRepository = FakeMembersRepository()
    ..members = [
      const Member(id: '1', name: '王奶奶', relation: '奶奶'),
    ];
  final familyRepository = FakeFamilyRepository()
    ..family = family
    ..users = [...users];

  await localStore.setJson('auth.cached_user', authRepository.me.toJson());
  await localStore.setJson('consent:1:privacy', {
    'version': ConsentVersions.privacy,
    'acceptedAt': '2026-12-31T00:00:00.000Z',
  });
  await localStore.setJson('consent:1:sensitive_health', {
    'version': ConsentVersions.sensitiveHealth,
    'acceptedAt': '2026-12-31T00:00:00.000Z',
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(localStore),
        tokenStorageProvider.overrideWithValue(tokenStorage),
        authRepositoryProvider.overrideWithValue(authRepository),
        membersRepositoryProvider.overrideWithValue(membersRepository),
        familyRepositoryProvider.overrideWithValue(familyRepository),
      ],
      child: const HealthJournalApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('home_family_entry')));
  await tester.pumpAndSettle();
  return FamilyTestHarness(familyRepository, membersRepository);
}

const _owner = FamilyUser(
  userId: '1',
  nickname: '用户8569',
  phoneMasked: '138****8569',
  role: FamilyRoles.owner,
  isSelf: true,
);

const _manager = FamilyUser(
  userId: '2',
  nickname: '用户8000',
  phoneMasked: '139****5695',
  role: FamilyRoles.manager,
  isSelf: false,
);

const _ownerFamily = FamilyInfo(
  id: '5',
  name: '王奶奶的家',
  myRole: FamilyRoles.owner,
  userCount: 1,
  memberCount: 1,
);

const _ownerWithManagerFamily = FamilyInfo(
  id: '5',
  name: '王奶奶的家',
  myRole: FamilyRoles.owner,
  userCount: 2,
  memberCount: 1,
);

void main() {
  testWidgets('家庭管理页：展示信息与账号；生成/重置邀请码；输入邀请码二次确认后加入并刷新成员',
      (tester) async {
    final harness = await pumpFamilyApp(
      tester,
      family: _ownerFamily,
      users: const [_owner],
    );

    expect(find.text('家庭管理'), findsOneWidget);
    expect(find.text('王奶奶的家'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('family_role_chip')),
        matching: find.text('所有者'),
      ),
      findsOneWidget,
    );
    expect(find.text('尚未生成邀请码'), findsOneWidget);

    // 生成邀请码
    await scrollToKey(tester, const Key('family_invite_generate_button'));
    await tester.tap(find.byKey(const Key('family_invite_generate_button')));
    await tester.pumpAndSettle();
    expect(harness.familyRepo.calls, contains('generateInviteCode'));
    expect(find.byKey(const Key('family_invite_code')), findsOneWidget);
    expect(find.text('246810'), findsOneWidget);
    await scrollToKey(tester, const Key('family_invite_reset_button'));
    expect(find.byKey(const Key('family_invite_reset_button')), findsOneWidget);

    // 重置邀请码：需二次确认
    await tester.tap(find.byKey(const Key('family_invite_reset_button')));
    await tester.pumpAndSettle();
    expect(find.text('重置邀请码'), findsWidgets);
    await tester.tap(
      find.byKey(const Key('family_invite_reset_confirm_button')),
    );
    await tester.pumpAndSettle();
    expect(
      harness.familyRepo.calls
          .where((call) => call == 'generateInviteCode')
          .length,
      2,
    );

    // 加入家庭：6 位数字校验 + 二次确认 + 成功后刷新成员
    final fetchBefore = harness.membersRepo.fetchCalls;
    await scrollToKey(tester, const Key('family_join_code_field'));
    await tester.enterText(
      find.byKey(const Key('family_join_code_field')),
      '654321',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('family_join_button')));
    await tester.pumpAndSettle();
    expect(find.text('加入家庭'), findsWidgets);
    expect(find.textContaining('加入后可以查看该家庭的全部健康数据'), findsOneWidget);
    await tester.tap(find.byKey(const Key('family_join_confirm_button')));
    await tester.pumpAndSettle();

    expect(harness.familyRepo.joinedCodes, ['654321']);
    expect(harness.membersRepo.fetchCalls, greaterThan(fetchBefore));
    final field = tester.widget<TextField>(
      find.byKey(const Key('family_join_code_field')),
    );
    expect(field.controller?.text, isEmpty);
    expect(find.text('已加入家庭'), findsOneWidget);
  });

  testWidgets('家庭管理页：所有者移除账号、发起解散并在冷静期取消', (tester) async {
    final harness = await pumpFamilyApp(
      tester,
      family: _ownerWithManagerFamily,
      users: const [_owner, _manager],
    );

    await scrollToKey(tester, const Key('family_remove_2'));
    expect(find.text('家庭账号（2/5）'), findsOneWidget);
    expect(find.byKey(const Key('family_user_2')), findsOneWidget);
    expect(find.byKey(const Key('family_transfer_2')), findsOneWidget);
    expect(find.byKey(const Key('family_remove_2')), findsOneWidget);

    // 移除账号（二次确认）
    await tester.tap(find.byKey(const Key('family_remove_2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('移除后对方立即失去本家庭全部数据的访问权'), findsOneWidget);
    await tester.tap(find.byKey(const Key('family_remove_confirm_button')));
    await tester.pumpAndSettle();
    expect(harness.familyRepo.removedUserIds, ['2']);
    expect(find.byKey(const Key('family_user_2')), findsNothing);
    expect(find.text('用户8000'), findsNothing);

    // 发起解散：显示冷静期提示与取消按钮
    await scrollToKey(tester, const Key('family_dissolve_button'));
    await tester.tap(find.byKey(const Key('family_dissolve_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('7 天冷静期'), findsWidgets);
    await tester.tap(find.byKey(const Key('family_dissolve_confirm_button')));
    await tester.pumpAndSettle();
    expect(harness.familyRepo.calls, contains('requestDissolve'));
    await scrollToKey(tester, const Key('family_dissolve_cancel_button'));
    expect(find.byKey(const Key('family_dissolve_notice')), findsOneWidget);
    expect(
      find.byKey(const Key('family_dissolve_cancel_button')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('family_dissolve_button')), findsNothing);

    // 取消解散
    await tester.tap(find.byKey(const Key('family_dissolve_cancel_button')));
    await tester.pumpAndSettle();
    expect(harness.familyRepo.calls, contains('cancelDissolve'));
    expect(find.byKey(const Key('family_dissolve_notice')), findsNothing);
    await scrollToKey(tester, const Key('family_dissolve_button'));
    expect(find.byKey(const Key('family_dissolve_button')), findsOneWidget);
  });

  testWidgets('家庭管理页：所有者转让后降为管理者，操作按钮消失', (tester) async {
    final harness = await pumpFamilyApp(
      tester,
      family: _ownerWithManagerFamily,
      users: const [_owner, _manager],
    );

    await scrollToKey(tester, const Key('family_transfer_2'));
    await tester.tap(find.byKey(const Key('family_transfer_2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('转让后你将变为管理者'), findsOneWidget);
    await tester.tap(find.byKey(const Key('family_transfer_confirm_button')));
    await tester.pumpAndSettle();

    expect(harness.familyRepo.transferredUserIds, ['2']);
    await scrollToKey(tester, const Key('family_role_chip'));
    expect(
      find.descendant(
        of: find.byKey(const Key('family_role_chip')),
        matching: find.text('管理者'),
      ),
      findsOneWidget,
    );
    await scrollToKey(tester, const Key('family_user_2'));
    expect(find.byKey(const Key('family_dissolve_button')), findsNothing);
    expect(find.byKey(const Key('family_transfer_2')), findsNothing);
    expect(find.byKey(const Key('family_remove_2')), findsNothing);
  });

  testWidgets('家庭管理页：管理者无移除/转让/解散操作，可生成邀请码', (tester) async {
    const selfManager = FamilyUser(
      userId: '2',
      nickname: '用户8000',
      role: FamilyRoles.manager,
      isSelf: true,
    );
    await pumpFamilyApp(
      tester,
      family: const FamilyInfo(
        id: '5',
        name: '王奶奶的家',
        myRole: FamilyRoles.manager,
        userCount: 2,
        memberCount: 1,
      ),
      users: const [_owner, selfManager],
    );

    expect(
      find.descendant(
        of: find.byKey(const Key('family_role_chip')),
        matching: find.text('管理者'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('family_dissolve_button')), findsNothing);
    expect(find.byKey(const Key('family_remove_1')), findsNothing);
    expect(find.byKey(const Key('family_transfer_1')), findsNothing);
    await scrollToKey(tester, const Key('family_invite_generate_button'));
    expect(find.byKey(const Key('family_invite_generate_button')), findsOneWidget);
  });
}
