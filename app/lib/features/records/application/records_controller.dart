import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../data/records_repository.dart';
import '../domain/record.dart';

class RecordsState {
  const RecordsState({
    this.loading = false,
    this.loaded = false,
    this.records = const <HealthRecord>[],
    this.error,
  });

  final bool loading;
  final bool loaded;
  final List<HealthRecord> records;
  final String? error;
}

/// 某个成员的健康记录列表与增删改。
class RecordsController extends StateNotifier<RecordsState> {
  RecordsController({
    required this.repository,
    required this.memberId,
    bool autoLoad = true,
  }) : super(RecordsState(loading: autoLoad)) {
    if (autoLoad) {
      unawaited(load());
    }
  }

  final RecordsRepository repository;
  final String memberId;

  Future<void> load() async {
    state = const RecordsState(loading: true);
    try {
      final records = await repository.fetchRecords(memberId);
      if (!mounted) return;
      state = RecordsState(loaded: true, records: _sorted(records));
    } on ApiException catch (error) {
      if (!mounted) return;
      state = RecordsState(loaded: true, error: error.message);
    } catch (_) {
      if (!mounted) return;
      state = const RecordsState(loaded: true, error: '加载健康记录失败，请稍后重试');
    }
  }

  Future<HealthRecord> create({
    required int type,
    String? title,
    required String occurredAt,
    String? facility,
    String? department,
    String? doctor,
    String? diagnosis,
    String? notes,
    int? source,
    Map<String, dynamic>? extra,
    List<Map<String, dynamic>>? items,
  }) async {
    final record = await repository.createRecord(
      memberId: memberId,
      type: type,
      title: title,
      occurredAt: occurredAt,
      facility: facility,
      department: department,
      doctor: doctor,
      diagnosis: diagnosis,
      notes: notes,
      source: source,
      extra: extra,
      items: items,
    );
    if (mounted) {
      state = RecordsState(
        loaded: true,
        records: _sorted([...state.records, record]),
      );
    }
    return record;
  }

  Future<HealthRecord> update(
    String recordId,
    Map<String, dynamic> changes,
  ) async {
    final updated = await repository.updateRecord(recordId, changes);
    if (mounted) {
      state = RecordsState(
        loaded: true,
        records: _sorted(
          state.records
              .map((record) => record.id == recordId ? updated : record)
              .toList(),
        ),
      );
    }
    return updated;
  }

  Future<void> delete(String recordId) async {
    await repository.deleteRecord(recordId);
    if (!mounted) return;
    state = RecordsState(
      loaded: state.loaded,
      records: state.records.where((record) => record.id != recordId).toList(),
    );
  }

  List<HealthRecord> _sorted(List<HealthRecord> records) {
    final list = [...records];
    list.sort((a, b) {
      final byTime = b.occurredAt.compareTo(a.occurredAt);
      if (byTime != 0) return byTime;
      final aId = BigInt.tryParse(a.id);
      final bId = BigInt.tryParse(b.id);
      if (aId != null && bId != null) return bId.compareTo(aId);
      return b.id.compareTo(a.id);
    });
    return list;
  }
}

final recordsControllerProvider = StateNotifierProvider.autoDispose
    .family<RecordsController, RecordsState, String>((ref, memberId) {
  return RecordsController(
    repository: ref.watch(recordsRepositoryProvider),
    memberId: memberId,
  );
});
