import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/current_member/current_member_provider.dart';
import '../application/records_controller.dart';
import '../domain/record.dart';
import 'checkup_record_edit_page.dart';
import 'daily_measure_record_edit_page.dart';

/// 新建记录入口：按类型分发到对应表单（/records/new?type=n）。
class NewRecordPage extends ConsumerWidget {
  const NewRecordPage({super.key, required this.type});

  final int type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(currentMemberProvider);
    if (current == null) {
      return const _NoMemberScaffold();
    }
    switch (type) {
      case RecordTypes.checkup:
        return CheckupRecordEditPage(memberId: current.id);
      case RecordTypes.dailyMeasure:
        return DailyMeasureRecordEditPage(memberId: current.id);
      default:
        return _PendingFormPage(type: type);
    }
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
    switch (record.type) {
      case RecordTypes.checkup:
        return CheckupRecordEditPage(
          memberId: current.id,
          recordId: record.id,
          initialRecord: record,
        );
      case RecordTypes.dailyMeasure:
        return DailyMeasureRecordEditPage(
          memberId: current.id,
          recordId: record.id,
          initialRecord: record,
        );
      default:
        return _PendingFormPage(type: record.type);
    }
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

/// 其余记录类型表单在后续提交中接入。
class _PendingFormPage extends StatelessWidget {
  const _PendingFormPage({required this.type});

  final int type;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(RecordTypes.label(type))),
      body: const Center(child: Text('该记录类型录入即将上线')),
    );
  }
}
