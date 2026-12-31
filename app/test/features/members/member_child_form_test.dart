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

class _Harness {
  _Harness() {
    authRepository.me = const AppUser(id: '1', nickname: '测试用户');
  }

  final localStore = InMemoryLocalStore();
  final tokenStorage = FakeTokenStorage(
    accessToken: 'access-1',
    refreshToken: 'refresh-1',
  );
  final authRepository = FakeAuthRepository();
  final membersRepository = FakeMembersRepository();

  Future<void> pump(WidgetTester tester) async {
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
  }

  Future<void> openNewMemberPage(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('member_switcher_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('member_switcher_add_button')));
    await tester.pumpAndSettle();
    expect(find.text('新建成员'), findsOneWidget);
  }
}

Future<void> _tapMemberSave(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final saveButton = find.byKey(const Key('member_save_button'));
  await tester.ensureVisible(saveButton);
  await tester.pumpAndSettle();
  await tester.tap(saveButton);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('完整档案表单：字段提交、紧急联系人、草稿自动保存与清除', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    await h.openNewMemberPage(tester);

    await tester.enterText(find.byKey(const Key('member_name_field')), '王奶奶');
    await tester.enterText(find.byKey(const Key('member_relation_field')), '奶奶');
    await tester.tap(find.byKey(const Key('member_gender_field')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('女').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('member_birth_date_field')),
      '1955-03-08',
    );
    await tester.enterText(find.byKey(const Key('member_height_field')), '160.5');
    await tester.enterText(find.byKey(const Key('member_weight_field')), '55.5');
    await tester.tap(find.byKey(const Key('member_blood_type_field')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A 型').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('member_managed_switch')));
    await tester.tap(find.byKey(const Key('member_managed_switch')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('member_emergency_name_field')),
      '张三',
    );
    await tester.enterText(
      find.byKey(const Key('member_emergency_phone_field')),
      '13800138000',
    );
    await tester.pumpAndSettle();

    // 草稿自动保存
    final draft = await h.localStore.getJson('member_draft:new');
    expect(draft?['name'], '王奶奶');
    expect(draft?['gender'], 2);
    expect(draft?['bloodType'], 1);
    expect(draft?['isManaged'], true);
    expect(draft?['emergencyPhone'], '13800138000');

    await _tapMemberSave(tester);

    // 成人档案不弹出监护人确认
    expect(find.text('监护人确认'), findsNothing);
    final call = h.membersRepository.createCalls.single;
    expect(call['name'], '王奶奶');
    expect(call['relation'], '奶奶');
    expect(call['gender'], 2);
    expect(call['birthDate'], '1955-03-08');
    expect(call['heightCm'], 160.5);
    expect(call['weightKg'], 55.5);
    expect(call['bloodType'], 1);
    expect(call['isManaged'], true);
    final contact = call['emergencyContact'] as EmergencyContact;
    expect(contact.name, '张三');
    expect(contact.phone, '13800138000');
    expect(call['guardianConfirmed'], false);
    expect(await h.localStore.getJson('member_draft:new'), isNull);
    expect(find.text('王奶奶（奶奶）'), findsWidgets);
  });

  testWidgets('儿童档案：不勾选监护人确认无法提交，勾选后可创建', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    await h.openNewMemberPage(tester);

    final childBirth = '${DateTime.now().year - 5}-01-01';
    await tester.enterText(find.byKey(const Key('member_name_field')), '小宝');
    await tester.enterText(
      find.byKey(const Key('member_birth_date_field')),
      childBirth,
    );
    await tester.pumpAndSettle();
    expect(find.text('未满 14 周岁，保存时需确认监护人同意'), findsOneWidget);

    await _tapMemberSave(tester);

    expect(find.text('监护人确认'), findsOneWidget);
    FilledButton confirmButton() => tester.widget<FilledButton>(
          find.byKey(const Key('guardian_confirm_button')),
        );
    expect(confirmButton().onPressed, isNull);
    expect(h.membersRepository.createCalls, isEmpty);

    // 取消后不创建
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('监护人确认'), findsNothing);
    expect(find.text('新建成员'), findsOneWidget);
    expect(h.membersRepository.createCalls, isEmpty);

    // 再次保存，勾选监护人确认后创建
    await _tapMemberSave(tester);
    await tester.tap(find.byKey(const Key('guardian_confirm_checkbox')));
    await tester.pumpAndSettle();
    expect(confirmButton().onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('guardian_confirm_button')));
    await tester.pumpAndSettle();

    final call = h.membersRepository.createCalls.single;
    expect(call['name'], '小宝');
    expect(call['birthDate'], childBirth);
    expect(call['guardianConfirmed'], true);
    expect(find.text('小宝'), findsWidgets);
    expect(await h.localStore.getJson('member_draft:new'), isNull);
  });

  testWidgets('紧急联系人只填一项或格式错误时校验拦截', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    await h.openNewMemberPage(tester);

    await tester.enterText(find.byKey(const Key('member_name_field')), '爷爷');
    await tester.ensureVisible(
      find.byKey(const Key('member_emergency_phone_field')),
    );
    await tester.enterText(
      find.byKey(const Key('member_emergency_phone_field')),
      '12345',
    );
    await _tapMemberSave(tester);

    expect(find.text('请填写紧急联系人姓名'), findsOneWidget);
    expect(find.text('请输入正确的 11 位手机号'), findsOneWidget);
    expect(h.membersRepository.createCalls, isEmpty);
  });
}
