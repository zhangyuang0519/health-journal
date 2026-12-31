import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/application/auth_controller.dart';
import '../../features/members/data/members_repository.dart';
import '../storage/local_store.dart';
import 'current_member.dart';

/// 当前成员全局状态：App 任意时刻只有一个当前成员，按账号各自维护。
/// 本地按 userId 隔离持久化；切换时同步服务端 `PUT /me/current-member`。
class CurrentMemberController extends StateNotifier<CurrentMember?> {
  CurrentMemberController({
    required this.store,
    required this.userId,
    this.repository,
  }) : super(null) {
    unawaited(load());
  }

  final LocalStore store;
  final String? userId;

  /// 为空时（单测/离线场景）只做本地持久化。
  final MembersRepository? repository;

  static String storageKey(String uid) => 'current_member:$uid';

  Future<void> load() async {
    final uid = userId;
    if (uid == null) {
      return;
    }
    final json = await store.getJson(storageKey(uid));
    if (!mounted || state != null) {
      return;
    }
    if (json == null) {
      return;
    }
    try {
      state = CurrentMember.fromJson(json);
    } catch (_) {
      state = null;
    }
  }

  /// 只恢复本地状态，不请求服务端（用于启动/列表对账）。
  Future<void> restore(CurrentMember member) async {
    state = member;
    final uid = userId;
    if (uid != null) {
      await store.setJson(storageKey(uid), member.toJson());
    }
  }

  /// 切换当前成员：先同步服务端（失败则不改状态），成功后写本地缓存。
  Future<void> select(CurrentMember member) async {
    final repo = repository;
    if (repo != null) {
      await repo.setCurrentMember(member.id);
    }
    await restore(member);
  }

  Future<void> clear() async {
    state = null;
    final uid = userId;
    if (uid != null) {
      await store.remove(storageKey(uid));
    }
  }
}

final StateNotifierProvider<CurrentMemberController, CurrentMember?>
    currentMemberProvider =
    StateNotifierProvider<CurrentMemberController, CurrentMember?>((ref) {
  final store = ref.watch(localStoreProvider);
  final userId = ref.watch(
    authControllerProvider.select((state) => state.user?.id),
  );
  final repository = ref.watch(membersRepositoryProvider);
  return CurrentMemberController(
    store: store,
    userId: userId,
    repository: repository,
  );
});
