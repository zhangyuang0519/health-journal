import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/current_member/current_member_provider.dart';
import '../application/records_controller.dart';
import '../domain/record.dart';
import '../domain/record_prefill.dart';
import 'checkup_record_edit_page.dart';
import 'daily_measure_record_edit_page.dart';
import 'medication_record_edit_page.dart';
import 'revisit_record_edit_page.dart';
import 'visit_record_edit_page.dart';

/// 新建记录入口：按类型分发到对应表单（/records/new?type=n）；
/// 可从 AI 快捷记录卡片传入 prefill 预填表单（步骤 19）。
class NewRecordPage extends ConsumerWidget {
  const NewRecordPage({super.key, required this.type, this.prefill});

  final int type;
  final RecordPrefill? prefill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(currentMemberProvider);
    if (current == null) {
      return const _NoMemberScaffold();
    }
    return _buildRecordForm(type, current.id, null, prefill: prefill);
  }
}

/// 编辑记录入口：按记录类型分发到对应表单（/records/:id/edit）。
class EditRecordPage extends ConsumerWidget {
  const EditRecordPage({super.key, required this.recordId});

  final String recordId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(currentMemberProvider);
    if (current == null) {
      return const _NoMemberScaffold();
    }
    final state = ref.watch(recordsControllerProvider(current.id));
    HealthRecord? record;
    for (final entry in state.records) {
      if (entry.id == recordId) {
        record = entry;
        break;
      }
    }
    if (record == null) {
      if (state.loading || !state.loaded) {
        return Scaffold(
          appBar: AppBar(title: const Text('编辑记录')),
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      return Scaffold(
        appBar: AppBar(title: const Text('编辑记录')),
        body: const Center(child: Text('记录不存在或已被删除')),
      );
    }
    return _buildRecordForm(record.type, current.id, record);
  }
}

Widget _buildRecordForm(
  int type,
  String memberId,
  HealthRecord? record, {
  RecordPrefill? prefill,
}) {
  switch (type) {
    case RecordTypes.checkup:
      return CheckupRecordEditPage(
        memberId: memberId,
        recordId: record?.id,
        initialRecord: record,
        prefill: prefill,
      );
    case RecordTypes.visit:
      return VisitRecordEditPage(
        memberId: memberId,
        recordId: record?.id,
        initialRecord: record,
      );
    case RecordTypes.revisit:
      return RevisitRecordEditPage(
        memberId: memberId,
        recordId: record?.id,
        initialRecord: record,
      );
    case RecordTypes.dailyMeasure:
      return DailyMeasureRecordEditPage(
        memberId: memberId,
        recordId: record?.id,
        initialRecord: record,
        prefill: prefill,
      );
    case RecordTypes.medication:
      return MedicationRecordEditPage(
        memberId: memberId,
        recordId: record?.id,
        initialRecord: record,
      );
    default:
      return Scaffold(
        appBar: AppBar(title: const Text('健康记录')),
        body: const Center(child: Text('未知的记录类型')),
      );
  }
}

class _NoMemberScaffold extends StatelessWidget {
  const _NoMemberScaffold();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('健康记录')),
      body: const Center(child: Text('请先选择或添加健康成员')),
    );
  }
}
