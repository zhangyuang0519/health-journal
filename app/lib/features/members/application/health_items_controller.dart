import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../data/health_items_repository.dart';
import '../domain/health_item.dart';

class HealthItemsState {
  const HealthItemsState({
    this.loading = false,
    this.loaded = false,
    this.items = const <HealthItem>[],
    this.error,
  });

  final bool loading;
  final bool loaded;
  final List<HealthItem> items;
  final String? error;
}

/// 某个成员的健康档案项列表与增删改。
class HealthItemsController extends StateNotifier<HealthItemsState> {
  HealthItemsController({
    required this.repository,
    required this.memberId,
    bool autoLoad = true,
  }) : super(HealthItemsState(loading: autoLoad)) {
    if (autoLoad) {
      unawaited(load());
    }
  }

  final HealthItemsRepository repository;
  final String memberId;

  Future<void> load() async {
    state = const HealthItemsState(loading: true);
    try {
      final items = await repository.fetchHealthItems(memberId);
      if (!mounted) return;
      state = HealthItemsState(loaded: true, items: _sorted(items));
    } on ApiException catch (error) {
      if (!mounted) return;
      state = HealthItemsState(loaded: true, error: error.message);
    } catch (_) {
      if (!mounted) return;
      state = const HealthItemsState(loaded: true, error: '加载健康档案失败，请稍后重试');
    }
  }

  Future<HealthItem> create({
    required int type,
    required String name,
    Map<String, dynamic>? detail,
    int status = 1,
    String? notedAt,
  }) async {
    final item = await repository.createHealthItem(
      memberId,
      type: type,
      name: name,
      detail: detail,
      status: status,
      notedAt: notedAt,
    );
    if (mounted) {
      state = HealthItemsState(
        loaded: true,
        items: _sorted([...state.items, item]),
      );
    }
    return item;
  }

  Future<HealthItem> update(
    String itemId, {
    required int type,
    required String name,
    Map<String, dynamic>? detail,
    required int status,
    String? notedAt,
  }) async {
    final updated = await repository.updateHealthItem(
      memberId,
      itemId,
      type: type,
      name: name,
      detail: detail,
      status: status,
      notedAt: notedAt,
    );
    if (mounted) {
      state = HealthItemsState(
        loaded: true,
        items: _sorted(
          state.items
              .map((item) => item.id == itemId ? updated : item)
              .toList(),
        ),
      );
    }
    return updated;
  }

  Future<void> delete(String itemId) async {
    await repository.deleteHealthItem(memberId, itemId);
    if (!mounted) return;
    state = HealthItemsState(
      loaded: state.loaded,
      items: state.items.where((item) => item.id != itemId).toList(),
    );
  }

  List<HealthItem> _sorted(List<HealthItem> items) {
    final list = [...items];
    list.sort((a, b) {
      final byType = a.type.compareTo(b.type);
      if (byType != 0) return byType;
      final aId = BigInt.tryParse(a.id);
      final bId = BigInt.tryParse(b.id);
      if (aId != null && bId != null) return aId.compareTo(bId);
      return a.id.compareTo(b.id);
    });
    return list;
  }
}

final healthItemsControllerProvider = StateNotifierProvider.autoDispose
    .family<HealthItemsController, HealthItemsState, String>((ref, memberId) {
  return HealthItemsController(
    repository: ref.watch(healthItemsRepositoryProvider),
    memberId: memberId,
  );
});
