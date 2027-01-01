import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../data/family_repository.dart';
import '../domain/family_models.dart';

class FamilyState {
  const FamilyState({
    this.loading = false,
    this.loaded = false,
    this.family,
    this.users = const <FamilyUser>[],
    this.error,
  });

  final bool loading;
  final bool loaded;
  final FamilyInfo? family;
  final List<FamilyUser> users;
  final String? error;

  FamilyState copyWith({
    bool? loading,
    bool? loaded,
    FamilyInfo? family,
    List<FamilyUser>? users,
    Object? error = _unset,
  }) {
    return FamilyState(
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      family: family ?? this.family,
      users: users ?? this.users,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}

const Object _unset = Object();

/// 家庭管理状态：家庭信息（角色/邀请码/冷静期）与账号列表。
/// 所有写操作成功后重新拉取最新状态；失败返回用户可读错误提示。
class FamilyController extends StateNotifier<FamilyState> {
  FamilyController({required this.repository, bool autoLoad = true})
      : super(const FamilyState(loading: true)) {
    if (autoLoad) unawaited(load());
  }

  final FamilyRepository repository;

  Future<void> load() async {
    state = const FamilyState(loading: true);
    try {
      final family = await repository.fetchCurrent();
      final users = await repository.fetchUsers();
      if (!mounted) return;
      state = FamilyState(loaded: true, family: family, users: users);
    } on ApiException catch (error) {
      if (!mounted) return;
      state = FamilyState(loaded: true, error: error.message);
    } catch (_) {
      if (!mounted) return;
      state = const FamilyState(loaded: true, error: '加载家庭信息失败，请稍后重试');
    }
  }

  Future<String?> generateInviteCode() =>
      _runAction(() => repository.generateInviteCode());

  Future<String?> joinFamily(String inviteCode) =>
      _runAction(() => repository.joinFamily(inviteCode));

  Future<String?> removeUser(String userId) =>
      _runAction(() => repository.removeUser(userId));

  Future<String?> transferOwner(String userId) =>
      _runAction(() => repository.transferOwner(userId));

  Future<String?> requestDissolve() =>
      _runAction(() => repository.requestDissolve());

  Future<String?> cancelDissolve() =>
      _runAction(() => repository.cancelDissolve());

  Future<String?> _runAction(Future<void> Function() action) async {
    try {
      await action();
      await _refreshQuietly();
      return null;
    } on ApiException catch (error) {
      return error.message;
    } catch (_) {
      return '操作失败，请稍后重试';
    }
  }

  Future<void> _refreshQuietly() async {
    try {
      final family = await repository.fetchCurrent();
      final users = await repository.fetchUsers();
      if (!mounted) return;
      state = FamilyState(loaded: true, family: family, users: users);
    } catch (_) {
      // 写操作已成功；刷新失败时保留旧数据，用户可下拉/重试刷新
    }
  }
}

final StateNotifierProvider<FamilyController, FamilyState>
    familyControllerProvider =
    StateNotifierProvider<FamilyController, FamilyState>((ref) {
  return FamilyController(repository: ref.watch(familyRepositoryProvider));
});
