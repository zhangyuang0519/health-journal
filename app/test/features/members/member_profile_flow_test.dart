import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/app/app.dart';
import 'package:health_journal/core/storage/local_store.dart';
import 'package:health_journal/core/storage/storage_providers.dart';
import 'package:health_journal/features/auth/application/consent_versions.dart';
import 'package:health_journal/features/auth/data/auth_repository.dart';
import 'package:health_journal/features/auth/domain/auth_models.dart';
import 'package:health_journal/features/members/data/health_items_repository.dart';
import 'package:health_journal/features/members/data/members_repository.dart';
import 'package:health_journal/features/members/domain/health_item.dart';
import 'package:health_journal/features/members/domain/member.dart';

import '../../helpers/fakes.dart';

void main() {
  testWidgets('成员档案页：基本信息展示、编辑基本信息、健康档案项增删改', (tester) async {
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
        const Member(
          id: '1',
          name: '王奶奶',
          relation: '奶奶',
          gender: 2,
          birthDate: '1955-03-08',
          heightCm: 160.5,
          weightKg: 55.5,
          bloodType: 1,
          isManaged: true,
          emergencyContact: EmergencyContact(
            name: '张三',
            phone: '13800138000',
          ),
        ),
      ];
    final healthItemsRepository = FakeHealthItemsRepository()
      ..seed('1', [
        const HealthItem(
          id: '7',
          type: HealthItemTypes.allergy,
          name: '青霉素',
          detail: {'reaction': '皮疹'},
          status: 1,
          notedAt: '2020-05-01',
        ),
      ]);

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
          healthItemsRepositoryProvider
              .overrideWithValue(healthItemsRepository),
        ],
        child: const HealthJournalApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 首页 → 成员管理 → 成员档案
    await tester.tap(find.byKey(const Key('home_members_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('member_profile_1')));
    await tester.pumpAndSettle();

    expect(find.text('王奶奶 的健康档案'), findsOneWidget);
    expect(find.text('160.5 cm'), findsOneWidget);
    expect(find.text('55.5 kg'), findsOneWidget);
    expect(find.text('A 型'), findsOneWidget);
    expect(find.text('张三  13800138000'), findsOneWidget);
    expect(find.text('1955-03-08'), findsOneWidget);

    // 过敏标签页：已有档案项展示
    await tester.tap(find.text('过敏'));
    await tester.pumpAndSettle();
    expect(find.text('青霉素'), findsOneWidget);
    expect(find.text('过敏反应：皮疹'), findsOneWidget);
    expect(find.text('2020-05-01'), findsOneWidget);

    // 编辑过敏项
    await tester.tap(find.byKey(const Key('health_item_edit_7')));
    await tester.pumpAndSettle();
    expect(find.text('编辑过敏'), findsOneWidget);
    final nameField = tester.widget<TextFormField>(
      find.byKey(const Key('health_item_name_field')),
    );
    expect(nameField.controller?.text, '青霉素');
    await tester.enterText(
      find.byKey(const Key('health_item_name_field')),
      '头孢',
    );
    await tester.enterText(
      find.byKey(const Key('health_item_reaction_field')),
      '呼吸困难',
    );
    await tester.ensureVisible(find.byKey(const Key('health_item_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('health_item_save_button')));
    await tester.pumpAndSettle();

    expect(find.text('头孢'), findsOneWidget);
    expect(find.text('过敏反应：呼吸困难'), findsOneWidget);
    final updateCall = healthItemsRepository.updateCalls.last;
    expect(updateCall['memberId'], '1');
    expect(updateCall['itemId'], '7');
    expect(updateCall['name'], '头孢');
    expect(updateCall['detail'], {'reaction': '呼吸困难'});
    expect(updateCall['notedAt'], '2020-05-01');

    // 新增过敏项
    await tester.tap(find.byKey(const Key('health_item_add_1')));
    await tester.pumpAndSettle();
    expect(find.text('新增过敏'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('health_item_name_field')),
      '花生',
    );
    await tester.enterText(
      find.byKey(const Key('health_item_reaction_field')),
      '嘴唇肿',
    );
    await tester.enterText(
      find.byKey(const Key('health_item_date_field')),
      '2021-01-02',
    );
    await tester.ensureVisible(find.byKey(const Key('health_item_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('health_item_save_button')));
    await tester.pumpAndSettle();

    expect(find.text('花生'), findsOneWidget);
    expect(find.text('过敏反应：嘴唇肿'), findsOneWidget);
    final createCall = healthItemsRepository.createCalls.last;
    expect(createCall['memberId'], '1');
    expect(createCall['type'], HealthItemTypes.allergy);
    expect(createCall['name'], '花生');
    expect(createCall['detail'], {'reaction': '嘴唇肿'});
    expect(createCall['notedAt'], '2021-01-02');

    // 删除原档案项
    await tester.ensureVisible(find.byKey(const Key('health_item_delete_7')));
    await tester.tap(find.byKey(const Key('health_item_delete_7')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('health_item_delete_confirm_button')));
    await tester.pumpAndSettle();
    expect(find.text('头孢'), findsNothing);
    expect(healthItemsRepository.deleteCalls.single['itemId'], '7');
    expect(await localStore.getJson('health_item_draft:1:new'), isNull);

    // 用药标签页：新增带剂量/频次
    await tester.tap(find.text('用药'));
    await tester.pumpAndSettle();
    expect(find.text('暂无用药记录'), findsOneWidget);
    await tester.tap(find.byKey(const Key('health_item_add_3')));
    await tester.pumpAndSettle();
    expect(find.text('新增用药'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('health_item_name_field')),
      '氨氯地平',
    );
    await tester.enterText(
      find.byKey(const Key('health_item_dose_field')),
      '5mg',
    );
    await tester.enterText(
      find.byKey(const Key('health_item_frequency_field')),
      '每日一次',
    );
    await tester.ensureVisible(find.byKey(const Key('health_item_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('health_item_save_button')));
    await tester.pumpAndSettle();
    expect(find.text('氨氯地平'), findsOneWidget);
    expect(find.text('剂量：5mg；频次：每日一次'), findsOneWidget);
    expect(healthItemsRepository.createCalls.last['type'],
        HealthItemTypes.medication);
    expect(healthItemsRepository.createCalls.last['detail'], {
      'dose': '5mg',
      'frequency': '每日一次',
    });

    // 编辑基本信息：回填并保存
    await tester.tap(find.text('基本信息'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('member_edit_basic_button')));
    await tester.tap(find.byKey(const Key('member_edit_basic_button')));
    await tester.pumpAndSettle();
    expect(find.text('编辑成员'), findsOneWidget);
    final emergencyPhone = tester.widget<TextFormField>(
      find.byKey(const Key('member_emergency_phone_field')),
    );
    expect(emergencyPhone.controller?.text, '13800138000');
    await tester.enterText(
      find.byKey(const Key('member_height_field')),
      '161.5',
    );
    await tester.ensureVisible(find.byKey(const Key('member_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('member_save_button')));
    await tester.pumpAndSettle();

    expect(find.text('161.5 cm'), findsOneWidget);
    final memberUpdate = membersRepository.updateCalls.last;
    expect(memberUpdate['id'], '1');
    expect(memberUpdate['heightCm'], 161.5);
    final contact = memberUpdate['emergencyContact'] as EmergencyContact;
    expect(contact.name, '张三');
    expect(contact.phone, '13800138000');
  });
}
