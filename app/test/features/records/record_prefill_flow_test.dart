import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:health_journal/core/storage/local_store.dart';
import 'package:health_journal/features/members/data/members_repository.dart';
import 'package:health_journal/features/members/domain/member.dart';
import 'package:health_journal/features/records/data/metrics_repository.dart';
import 'package:health_journal/features/records/data/records_repository.dart';
import 'package:health_journal/features/records/domain/record_prefill.dart';
import 'package:health_journal/features/records/presentation/checkup_record_edit_page.dart';

import '../../helpers/fakes.dart';

void main() {
  testWidgets('体检报告表单支持快捷记录卡片预填指标项与备注', (tester) async {
    final localStore = InMemoryLocalStore();
    final membersRepository = FakeMembersRepository()
      ..members = [
        const Member(
          id: '1',
          name: '王奶奶',
          relation: '奶奶',
          gender: 2,
          birthDate: '1955-03-08',
        ),
      ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStoreProvider.overrideWithValue(localStore),
          membersRepositoryProvider.overrideWithValue(membersRepository),
          recordsRepositoryProvider.overrideWithValue(FakeRecordsRepository()),
          metricsRepositoryProvider.overrideWithValue(FakeMetricsRepository()),
        ],
        child: const MaterialApp(
          home: CheckupRecordEditPage(
            memberId: '1',
            prefill: RecordPrefill(
              note: '来自本次体检',
              items: [
                RecordPrefillItem(name: '空腹血糖', value: '5.6', unit: 'mmol/L'),
                RecordPrefillItem(
                  name: '白细胞计数',
                  value: '6.2',
                  unit: '10^9/L',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('新增体检报告'), findsOneWidget);
    expect(find.text('指标项（2）'), findsOneWidget);
    expect(find.text('空腹血糖'), findsOneWidget);
    expect(find.text('白细胞计数'), findsOneWidget);
    expect(find.text('单位 mmol/L'), findsOneWidget);
    expect(find.text('单位 10^9/L'), findsOneWidget);
    final notes = tester.widget<TextFormField>(
      find.byKey(const Key('checkup_notes_field')),
    );
    expect(notes.controller?.text, '来自本次体检');
    final firstValue = tester.widget<TextFormField>(
      find.byKey(const Key('checkup_item_value_0')),
    );
    expect(firstValue.initialValue, '5.6');
  });
}
