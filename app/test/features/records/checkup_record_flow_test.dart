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
import 'package:health_journal/features/records/data/metrics_repository.dart';
import 'package:health_journal/features/records/data/records_repository.dart';
import 'package:health_journal/features/records/domain/metric.dart';
import 'package:health_journal/features/records/domain/record.dart';
import 'package:health_journal/features/records/domain/record_item_draft.dart';

import '../../helpers/fakes.dart';

Metric hgbMetric() => Metric.fromJson({
      'id': '1',
      'code': 'HGB',
      'name': '血红蛋白',
      'aliases': ['血色素'],
      'category': '血常规',
      'defaultUnit': 'g/L',
      'conversions': {'g/L': 1, 'g/dL': 10},
      'isTrendable': true,
      'refRules': [
        {
          'sex': 'female',
          'ageMin': 18,
          'ageMax': 150,
          'min': 115,
          'max': 150,
          'text': '115–150',
        },
      ],
    });

void main() {
  testWidgets('体检报告手动录入：搜索指标、异常标记、印刷范围覆盖、草稿保存、保存/编辑/删除', (tester) async {
    final localStore = InMemoryLocalStore();
    final tokenStorage = FakeTokenStorage(
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
    );
    final authRepository = FakeAuthRepository()
      ..me = const AppUser(id: '1', nickname: '测试用户', currentMemberId: '1');
    final membersRepository = FakeMembersRepository()
      ..members = [
        const Member(
          id: '1',
          name: '测试妈妈',
          relation: '妈妈',
          gender: 2,
          birthDate: '1985-01-01',
        ),
      ];
    final recordsRepository = FakeRecordsRepository();
    final metricsRepository = FakeMetricsRepository()
      ..metrics = [hgbMetric()];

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
          recordsRepositoryProvider.overrideWithValue(recordsRepository),
          metricsRepositoryProvider.overrideWithValue(metricsRepository),
        ],
        child: const HealthJournalApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 首页 → 健康记录 → 添加 → 体检报告
    await tester.ensureVisible(find.byKey(const Key('home_records_entry')));
    await tester.tap(find.byKey(const Key('home_records_entry')));
    await tester.pumpAndSettle();
    expect(find.text('还没有健康记录'), findsOneWidget);

    await tester.tap(find.byKey(const Key('records_add_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('record_add_type_1')));
    await tester.pumpAndSettle();
    expect(find.text('新增体检报告'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('checkup_title_field')),
      '2026 年体检',
    );
    await tester.enterText(
      find.byKey(const Key('checkup_facility_field')),
      '市一院',
    );

    // 搜索并选择标准指标
    await tester.ensureVisible(find.byKey(const Key('checkup_add_item_button')));
    await tester.tap(find.byKey(const Key('checkup_add_item_button')));
    await tester.pumpAndSettle();
    expect(find.text('选择标准指标'), findsOneWidget);
    await tester.tap(find.byKey(const Key('metric_option_HGB')));
    await tester.pumpAndSettle();
    expect(find.text('血红蛋白'), findsOneWidget);
    expect(find.text('参考范围 115–150 g/L'), findsOneWidget);

    // 输入数值 100 → 自动判定偏低
    await tester.enterText(find.byKey(const Key('checkup_item_value_0')), '100');
    await tester.pump();
    expect(find.text('↓ 偏低'), findsOneWidget);

    // 按报告印刷范围覆盖参考范围 90–110 → 判定正常
    await tester.tap(find.byKey(const Key('checkup_item_edit_0')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('checkup_item_edit_ref_min')),
      '90',
    );
    await tester.enterText(
      find.byKey(const Key('checkup_item_edit_ref_max')),
      '110',
    );
    await tester.tap(find.byKey(const Key('checkup_item_edit_save_button')));
    await tester.pumpAndSettle();
    expect(find.text('正常'), findsOneWidget);
    expect(find.text('参考范围 90–110 g/L'), findsOneWidget);

    // 再添加一条自定义指标（搜不到时手动填写）
    await tester.ensureVisible(find.byKey(const Key('checkup_add_item_button')));
    await tester.tap(find.byKey(const Key('checkup_add_item_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('metric_search_custom_button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('metric_custom_name_field')),
      '某新型指标',
    );
    await tester.tap(find.byKey(const Key('metric_custom_name_confirm_button')));
    await tester.pumpAndSettle();
    expect(find.text('某新型指标'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('checkup_item_value_1')), '阴性');
    await tester.pump();

    final expectedDate =
        tester.widget<TextFormField>(find.byKey(const Key('checkup_date_field')))
            .controller
            ?.text;
    expect(expectedDate, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));

    // 草稿已自动保存
    final draftRaw =
        localStore.debugValues['record_draft:1:1:new'] as String?;
    expect(draftRaw, isNotNull);
    expect(draftRaw, contains('2026 年体检'));
    expect(draftRaw, contains('某新型指标'));

    // 保存 → 回到列表
    await tester.ensureVisible(find.byKey(const Key('checkup_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('checkup_save_button')));
    await tester.pumpAndSettle();

    expect(recordsRepository.createCalls, hasLength(1));
    final createCall = recordsRepository.createCalls.single;
    expect(createCall['memberId'], '1');
    expect(createCall['type'], RecordTypes.checkup);
    expect(createCall['title'], '2026 年体检');
    expect(createCall['facility'], '市一院');
    expect(createCall['occurredAt'], expectedDate);
    final createdItems = createCall['items'] as List;
    expect(createdItems, hasLength(2));
    expect(createdItems[0], {
      'name': '血红蛋白',
      'metricId': '1',
      'rawName': '血红蛋白',
      'category': '血常规',
      'valueNum': 100.0,
      'unit': 'g/L',
      'refMin': 90.0,
      'refMax': 110.0,
    });
    expect(createdItems[1], {
      'name': '某新型指标',
      'rawName': '某新型指标',
      'valueText': '阴性',
    });
    expect(localStore.debugValues.containsKey('record_draft:1:1:new'), isFalse);

    // 列表中看到新记录
    expect(find.text('2026 年体检'), findsOneWidget);
    expect(find.text('2 项指标'), findsOneWidget);

    // 编辑：回填指标与数值，修改备注后保存
    await tester.tap(find.byKey(const Key('record_card_700')));
    await tester.pumpAndSettle();
    expect(find.text('编辑体检报告'), findsOneWidget);
    expect(find.text('血红蛋白'), findsOneWidget);
    expect(find.text('正常'), findsOneWidget);
    expect(find.text('某新型指标'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('checkup_notes_field')),
      '下次复查',
    );
    await tester.ensureVisible(find.byKey(const Key('checkup_save_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('checkup_save_button')));
    await tester.pumpAndSettle();

    expect(recordsRepository.updateCalls, hasLength(1));
    final updateCall = recordsRepository.updateCalls.single;
    expect(updateCall['recordId'], '700');
    final payload = updateCall['payload'] as Map<String, dynamic>;
    expect(payload['notes'], '下次复查');
    expect(payload['occurredAt'], expectedDate);
    expect(payload['items'], hasLength(2));

    // 删除记录
    await tester.tap(find.byKey(const Key('record_card_700')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('record_delete_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('record_delete_confirm_button')));
    await tester.pumpAndSettle();

    expect(recordsRepository.deleteCalls, ['700']);
    expect(find.text('还没有健康记录'), findsOneWidget);

    // 草稿反序列化同样保留指标信息
    final restored = RecordItemDraft.fromJson(
      {
        'metric': hgbMetric().toJson(),
        'metricId': '1',
        'name': '血红蛋白',
        'rawName': '血红蛋白',
        'category': '血常规',
        'valueText': '100',
        'unit': 'g/L',
        'refsAuto': true,
      },
      memberGender: 2,
      memberBirthDate: '1985-01-01',
    );
    expect(restored.flag, RecordFlags.low);
  });
}
