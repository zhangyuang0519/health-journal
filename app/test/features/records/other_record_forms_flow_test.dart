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
import 'package:health_journal/features/records/data/metrics_repository.dart';
import 'package:health_journal/features/records/data/records_repository.dart';
import 'package:health_journal/features/records/domain/record.dart';

import '../../helpers/fakes.dart';

Future<Widget> buildApp({
  required InMemoryLocalStore localStore,
  required FakeTokenStorage tokenStorage,
  required FakeAuthRepository authRepository,
  required FakeMembersRepository membersRepository,
  required FakeRecordsRepository recordsRepository,
  required FakeHealthItemsRepository healthItemsRepository,
}) async {
  await localStore.setJson('auth.cached_user', authRepository.me.toJson());
  await localStore.setJson('consent:1:privacy', {
    'version': ConsentVersions.privacy,
    'acceptedAt': '2026-12-31T00:00:00.000Z',
  });
  await localStore.setJson('consent:1:sensitive_health', {
    'version': ConsentVersions.sensitiveHealth,
    'acceptedAt': '2026-12-31T00:00:00.000Z',
  });
  return ProviderScope(
    overrides: [
      localStoreProvider.overrideWithValue(localStore),
      tokenStorageProvider.overrideWithValue(tokenStorage),
      authRepositoryProvider.overrideWithValue(authRepository),
      membersRepositoryProvider.overrideWithValue(membersRepository),
      recordsRepositoryProvider.overrideWithValue(recordsRepository),
      healthItemsRepositoryProvider.overrideWithValue(healthItemsRepository),
      metricsRepositoryProvider.overrideWithValue(FakeMetricsRepository()),
    ],
    child: const HealthJournalApp(),
  );
}

Future<void> openAddForm(WidgetTester tester, int type) async {
  await tester.tap(find.byKey(const Key('records_add_button')));
  await tester.pumpAndSettle();
  final option = find.byKey(Key('record_add_type_$type'));
  if (option.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      option,
      80,
      scrollable: find.descendant(
        of: find.byKey(const Key('record_add_type_list')),
        matching: find.byType(Scrollable),
      ),
    );
  } else {
    await tester.ensureVisible(option);
  }
  await tester.pumpAndSettle();
  await tester.tap(option);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('就诊/复诊提醒/用药记录：新建、列表展示、用药联动档案、编辑', (tester) async {
    final localStore = InMemoryLocalStore();
    final tokenStorage = FakeTokenStorage(
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
    );
    final authRepository = FakeAuthRepository()
      ..me = const AppUser(id: '1', nickname: '测试用户', currentMemberId: '1');
    final membersRepository = FakeMembersRepository()
      ..members = [const Member(id: '1', name: '王奶奶', relation: '奶奶')];
    final recordsRepository = FakeRecordsRepository();
    final healthItemsRepository = FakeHealthItemsRepository();

    await tester.pumpWidget(
      await buildApp(
        localStore: localStore,
        tokenStorage: tokenStorage,
        authRepository: authRepository,
        membersRepository: membersRepository,
        recordsRepository: recordsRepository,
        healthItemsRepository: healthItemsRepository,
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('home_records_entry')));
    await tester.tap(find.byKey(const Key('home_records_entry')));
    await tester.pumpAndSettle();

    // —— 就诊记录 ——
    await openAddForm(tester, RecordTypes.visit);
    expect(find.text('新增就诊记录'), findsOneWidget);
    final expectedDate = tester
        .widget<TextFormField>(find.byKey(const Key('visit_date_field')))
        .controller
        ?.text;
    expect(expectedDate, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    await tester.enterText(
      find.byKey(const Key('visit_facility_field')),
      '市一院',
    );
    await tester.enterText(
      find.byKey(const Key('visit_department_field')),
      '心内科',
    );
    await tester.enterText(
      find.byKey(const Key('visit_doctor_field')),
      '李医生',
    );
    await tester.enterText(
      find.byKey(const Key('visit_diagnosis_field')),
      '血压偏高，注意休息',
    );
    await tester.enterText(
      find.byKey(const Key('visit_prescription_field')),
      '氨氯地平',
    );
    await tester.enterText(find.byKey(const Key('visit_fee_field')), '120');
    await tester.enterText(
      find.byKey(const Key('visit_notes_field')),
      '两周后复查',
    );
    final visitDraft =
        localStore.debugValues['record_draft:1:2:new'] as String?;
    expect(visitDraft, contains('市一院'));
    await tester.ensureVisible(find.byKey(const Key('visit_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('visit_save_button')));
    await tester.pumpAndSettle();

    expect(recordsRepository.createCalls, hasLength(1));
    final visitCall = recordsRepository.createCalls[0];
    expect(visitCall['type'], RecordTypes.visit);
    expect(visitCall['occurredAt'], expectedDate);
    expect(visitCall['facility'], '市一院');
    expect(visitCall['department'], '心内科');
    expect(visitCall['doctor'], '李医生');
    expect(visitCall['diagnosis'], '血压偏高，注意休息');
    expect(visitCall['notes'], '两周后复查');
    expect(visitCall['extra'], {'prescription': '氨氯地平', 'fee': '120'});
    expect(
      localStore.debugValues.containsKey('record_draft:1:2:new'),
      isFalse,
    );
    expect(find.text('市一院 · 心内科'), findsOneWidget);
    expect(find.text('血压偏高，注意休息'), findsOneWidget);

    // —— 复诊提醒 ——
    await openAddForm(tester, RecordTypes.revisit);
    expect(find.text('新增复诊提醒'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('revisit_title_field')),
      '心内科复查',
    );
    await tester.enterText(
      find.byKey(const Key('revisit_date_field')),
      '2026-07-15',
    );
    await tester.enterText(
      find.byKey(const Key('revisit_remind_field')),
      '2026-07-14',
    );
    await tester.enterText(
      find.byKey(const Key('revisit_notes_field')),
      '带检查报告',
    );
    await tester.ensureVisible(find.byKey(const Key('revisit_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('revisit_save_button')));
    await tester.pumpAndSettle();

    final revisitCall = recordsRepository.createCalls[1];
    expect(revisitCall['type'], RecordTypes.revisit);
    expect(revisitCall['title'], '心内科复查');
    expect(revisitCall['occurredAt'], '2026-07-15');
    expect(revisitCall['notes'], '带检查报告');
    expect(revisitCall['extra'], {'remindAt': '2026-07-14'});
    expect(find.text('心内科复查'), findsOneWidget);
    expect(find.text('提醒日期 2026-07-14'), findsOneWidget);

    // —— 用药记录（同时记入档案长期用药）——
    await openAddForm(tester, RecordTypes.medication);
    expect(find.text('新增用药记录'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('medication_name_field')),
      '氨氯地平',
    );
    await tester.enterText(find.byKey(const Key('medication_dose_field')), '5mg');
    await tester.enterText(
      find.byKey(const Key('medication_frequency_field')),
      '每日一次',
    );
    await tester.enterText(
      find.byKey(const Key('medication_start_field')),
      '2026-06-01',
    );
    final medDraft =
        localStore.debugValues['record_draft:1:5:new'] as String?;
    expect(medDraft, contains('氨氯地平'));
    expect(medDraft, contains('每日一次'));
    await tester.ensureVisible(
      find.byKey(const Key('medication_archive_switch')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('medication_archive_switch')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('medication_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('medication_save_button')));
    await tester.pumpAndSettle();

    final medCall = recordsRepository.createCalls[2];
    expect(medCall['type'], RecordTypes.medication);
    expect(medCall['title'], '氨氯地平');
    expect(medCall['occurredAt'], '2026-06-01');
    expect(medCall['extra'], {
      'drugName': '氨氯地平',
      'dose': '5mg',
      'frequency': '每日一次',
      'startAt': '2026-06-01',
    });
    expect(healthItemsRepository.createCalls, hasLength(1));
    final archiveCall = healthItemsRepository.createCalls.single;
    expect(archiveCall['memberId'], '1');
    expect(archiveCall['type'], HealthItemTypes.medication);
    expect(archiveCall['name'], '氨氯地平');
    expect(archiveCall['detail'], {'dose': '5mg', 'frequency': '每日一次'});
    expect(archiveCall['notedAt'], '2026-06-01');
    expect(find.text('氨氯地平'), findsOneWidget);
    expect(find.text('5mg · 每日一次'), findsOneWidget);

    // —— 编辑就诊记录 ——
    await tester.tap(find.byKey(const Key('record_card_700')));
    await tester.pumpAndSettle();
    expect(find.text('编辑就诊记录'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('visit_facility_field')))
          .controller
          ?.text,
      '市一院',
    );
    await tester.enterText(find.byKey(const Key('visit_fee_field')), '150');
    await tester.ensureVisible(find.byKey(const Key('visit_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('visit_save_button')));
    await tester.pumpAndSettle();

    expect(recordsRepository.updateCalls, hasLength(1));
    final updateCall = recordsRepository.updateCalls.single;
    expect(updateCall['recordId'], '700');
    final payload = updateCall['payload'] as Map<String, dynamic>;
    expect(payload['facility'], '市一院');
    expect(payload['notes'], '两周后复查');
    expect(payload['occurredAt'], expectedDate);
    expect(payload['extra'], {'prescription': '氨氯地平', 'fee': '150'});
  });

  testWidgets('就诊/复诊/用药表单校验提示', (tester) async {
    final localStore = InMemoryLocalStore();
    final tokenStorage = FakeTokenStorage(
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
    );
    final authRepository = FakeAuthRepository()
      ..me = const AppUser(id: '1', nickname: '测试用户', currentMemberId: '1');
    final membersRepository = FakeMembersRepository()
      ..members = [const Member(id: '1', name: '王奶奶')];
    final recordsRepository = FakeRecordsRepository();

    await tester.pumpWidget(
      await buildApp(
        localStore: localStore,
        tokenStorage: tokenStorage,
        authRepository: authRepository,
        membersRepository: membersRepository,
        recordsRepository: recordsRepository,
        healthItemsRepository: FakeHealthItemsRepository(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('home_records_entry')));
    await tester.tap(find.byKey(const Key('home_records_entry')));
    await tester.pumpAndSettle();

    // 就诊记录全空
    await openAddForm(tester, RecordTypes.visit);
    await tester.ensureVisible(find.byKey(const Key('visit_save_button')));
    await tester.tap(find.byKey(const Key('visit_save_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('请至少填写医院、科室、医生或医生记录中的一项'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 复诊提醒提醒日期非法
    await openAddForm(tester, RecordTypes.revisit);
    await tester.enterText(
      find.byKey(const Key('revisit_remind_field')),
      '2026-13-40',
    );
    await tester.ensureVisible(find.byKey(const Key('revisit_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('revisit_save_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('提醒日期格式应为 YYYY-MM-DD'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 用药记录：药名必填、结束日期早于开始日期
    await openAddForm(tester, RecordTypes.medication);
    await tester.ensureVisible(
      find.byKey(const Key('medication_save_button')),
    );
    await tester.tap(find.byKey(const Key('medication_save_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('请填写药品名称'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('medication_name_field')), 'X');
    await tester.enterText(
      find.byKey(const Key('medication_start_field')),
      '2026-06-10',
    );
    await tester.enterText(
      find.byKey(const Key('medication_end_field')),
      '2026-06-01',
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.ensureVisible(
      find.byKey(const Key('medication_save_button')),
    );
    await tester.tap(find.byKey(const Key('medication_save_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('结束日期不能早于开始日期'), findsOneWidget);
    expect(recordsRepository.createCalls, isEmpty);
  });
}
