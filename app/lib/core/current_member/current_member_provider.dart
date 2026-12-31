import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/application/auth_controller.dart';
import '../storage/local_store.dart';
import 'current_member.dart';

/// 当前成员全局状态：App 任意时刻只有一个当前成员，按账号各自维护。
/// 本地按 userId 隔离持久化；服务端同步在步骤 9 接入 `PUT /me/current-member`。
class CurrentMemberController extends StateNotifier<CurrentMember?> {
  CurrentMemberController({
    required this.store,
    required this.userId,
  }) : super(null) {
    unawaited(load());
  }

  final LocalStore store;
  final String? userId;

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

  Future<void> select(CurrentMember member) async {
    state = member;
    final uid = userId;
    if (uid != null) {
      await store.setJson(storageKey(uid), member.toJson());
    }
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
  return CurrentMemberController(store: store, userId: userId);
});
