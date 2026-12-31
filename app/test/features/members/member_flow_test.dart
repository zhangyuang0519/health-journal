import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/app/app.dart';
import 'package:health_journal/core/storage/local_store.dart';
import 'package:health_journal/core/storage/storage_providers.dart';
import 'package:health_journal/features/auth/application/consent_versions.dart';
import 'package:health_journal/features/auth/data/auth_repository.dart';
import 'package:health_journal/features/auth/domain/auth_models.dart';
import 'package:health_journal/features/members/data/members_repository.dart';
import 'package:health_journal/features/members/domain/member.dart';

import '../../helpers/fakes.dart';

void main() {
  testWidgets('顶部成员切换器：确认后切换并同步服务端；成员管理可新建/编辑/删除',
      (tester) async {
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
        const Member(id: '2', name: '小明', relation: '儿子'),
      ];

    // 预置已登录 + 已完成两层同意的本地状态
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
        ],
        child: const HealthJournalApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 首页顶部成员切换器显示服务端 currentMemberId 对应成员
    expect(find.text('您好，测试用户'), findsOneWidget);
    expect(find.byKey(const Key('member_switcher_button')), findsOneWidget);
    expect(find.text('王奶奶（奶奶）'), findsWidgets);

    // 打开切换器 → 选择小明 → 确认弹窗 → 切换并同步服务端
    await tester.tap(find.byKey(const Key('member_switcher_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('member_switcher_item_1')), findsOneWidget);
    expect(find.byKey(const Key('member_switcher_item_2')), findsOneWidget);

    await tester.tap(find.byKey(const Key('member_switcher_item_2')));
    await tester.pumpAndSettle();
    expect(find.text('当前正在为【王奶奶】咨询，确定切换到【小明】吗？'), findsOneWidget);

    await tester.tap(find.byKey(const Key('member_switch_confirm_button')));
    await tester.pumpAndSettle();
    expect(membersRepository.setCurrentMemberCalls, ['2']);
    expect(find.text('小明（儿子）'), findsWidgets);
    final stored = await localStore.getJson('current_member:1');
    expect(stored?['id'], '2');

    // 进入成员管理页
    await tester.tap(find.byKey(const Key('member_switcher_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('member_switcher_manage_button')));
    await tester.pumpAndSettle();
    expect(find.text('成员管理'), findsOneWidget);
    expect(find.byKey(const Key('member_card_1')), findsOneWidget);
    expect(find.byKey(const Key('member_card_2')), findsOneWidget);

    // 编辑小明
    await tester.tap(find.byKey(const Key('member_edit_2')));
    await tester.pumpAndSettle();
    expect(find.text('编辑成员'), findsOneWidget);
    final relationField = tester.widget<TextFormField>(
      find.byKey(const Key('member_relation_field')),
    );
    expect(relationField.controller?.text, '儿子');
    await tester.enterText(
      find.byKey(const Key('member_name_field')),
      '小明明',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('member_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('member_save_button')));
    await tester.pumpAndSettle();
    expect(membersRepository.updateCalls.last['id'], '2');
    expect(membersRepository.updateCalls.last['name'], '小明明');
    expect(find.text('小明明（儿子）'), findsOneWidget);

    // 新建成员
    await tester.tap(find.byKey(const Key('member_add_button')));
    await tester.pumpAndSettle();
    expect(find.text('新建成员'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('member_name_field')),
      '外公',
    );
    await tester.enterText(
      find.byKey(const Key('member_relation_field')),
      '外公',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('member_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('member_save_button')));
    await tester.pumpAndSettle();
    expect(membersRepository.createCalls.single['name'], '外公');
    expect(find.byKey(const Key('member_card_100')), findsOneWidget);
    expect(find.text('外公（外公）'), findsOneWidget);
    // 提交成功后草稿清空
    expect(await localStore.getJson('member_draft:new'), isNull);

    // 删除新成员
    await tester.tap(find.byKey(const Key('member_delete_100')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('member_delete_confirm_button')));
    await tester.pumpAndSettle();
    expect(membersRepository.deleteCalls, ['100']);
    expect(find.byKey(const Key('member_card_100')), findsNothing);
  });
}
