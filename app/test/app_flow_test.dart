import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/app/app.dart';
import 'package:health_journal/core/storage/local_store.dart';
import 'package:health_journal/core/storage/storage_providers.dart';
import 'package:health_journal/features/auth/data/auth_repository.dart';
import 'package:health_journal/features/members/data/members_repository.dart';

import 'helpers/fakes.dart';

void main() {
  testWidgets('登录 → 两层同意 → 首页；重启保持登录态；退出回到登录页', (tester) async {
    final localStore = InMemoryLocalStore();
    final tokenStorage = FakeTokenStorage();
    final repository = FakeAuthRepository();
    final membersRepository = FakeMembersRepository();

    Widget buildApp() => ProviderScope(
          overrides: [
            localStoreProvider.overrideWithValue(localStore),
            tokenStorageProvider.overrideWithValue(tokenStorage),
            authRepositoryProvider.overrideWithValue(repository),
            membersRepositoryProvider.overrideWithValue(membersRepository),
          ],
          child: const HealthJournalApp(),
        );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // 未登录 → 登录页
    expect(find.byKey(const Key('login_phone_field')), findsOneWidget);

    // 发送验证码（显示开发环境验证码）
    await tester.enterText(
      find.byKey(const Key('login_phone_field')),
      '13800138000',
    );
    await tester.tap(find.byKey(const Key('login_send_code_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(repository.sendSmsCalls, 1);
    expect(find.byKey(const Key('login_dev_code_hint')), findsOneWidget);

    // 验证码登录 → 进入同意页
    await tester.enterText(find.byKey(const Key('login_code_field')), '123456');
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();
    expect(find.text('隐私保护提示'), findsOneWidget);

    // 两层同意都未勾选时按钮禁用
    FilledButton acceptButton() =>
        tester.widget<FilledButton>(find.byKey(const Key('consent_accept_button')));
    expect(acceptButton().onPressed, isNull);

    await tester.tap(find.byKey(const Key('consent_privacy_checkbox')));
    await tester.pump();
    expect(acceptButton().onPressed, isNull);

    await tester.tap(find.byKey(const Key('consent_sensitive_checkbox')));
    await tester.pump();
    expect(acceptButton().onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('consent_accept_button')));
    await tester.pumpAndSettle();
    expect(find.text('您好，测试用户'), findsOneWidget);
    expect(find.byKey(const Key('home_elder_mode_switch')), findsOneWidget);

    // 模拟杀掉 App 重开：同一份本地存储重新创建应用，仍保持登录态且不再要求同意
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(find.text('您好，测试用户'), findsOneWidget);
    expect(find.text('隐私保护提示'), findsNothing);

    // 退出登录 → 回到登录页，令牌清空
    await tester.tap(find.byKey(const Key('home_logout_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('login_phone_field')), findsOneWidget);
    expect(tokenStorage.accessToken, isNull);
    expect(repository.revokeCalls, 1);
  });
}
