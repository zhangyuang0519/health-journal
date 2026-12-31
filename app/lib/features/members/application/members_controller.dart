import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/current_member/current_member.dart';
import '../../../core/current_member/current_member_provider.dart';
import '../../../core/network/api_exception.dart';
import '../../auth/application/auth_controller.dart';
import '../data/members_repository.dart';
import '../domain/member.dart';

class MembersState {
  const MembersState({
    this.loading = false,
    this.loaded = false,
    this.members = const <Member>[],
    this.error,
  });

  final bool loading;
  final bool loaded;
  final List<Member> members;
  final String? error;
}

/// 家庭成员列表与当前成员对账：
/// - 登录后加载 `GET /members`，优先采用服务端记录的当前成员，其次本地缓存
/// - 只有一个成员且无当前成员时默认选中
/// - 新建/编辑/删除成员后同步刷新列表与当前成员
class MembersController extends StateNotifier<MembersState> {
  MembersController({
    required this.repository,
    required this.currentMember,
    required this.userId,
    this.serverCurrentMemberId,
    this.onCurrentMemberChanged,
    bool autoLoad = true,
  }) : super(MembersState(loading: userId != null && autoLoad)) {
    if (userId != null && autoLoad) {
      unawaited(load());
    }
  }

  final MembersRepository repository;
  final CurrentMemberController currentMember;
  final String? userId;

  /// 读取登录态中的服务端 currentMemberId。
  final String? Function()? serverCurrentMemberId;

  /// 当前成员变化后通知登录态缓存更新。
  final void Function(String? memberId)? onCurrentMemberChanged;

  Future<void> load() async {
    if (userId == null) {
      state = const MembersState(loaded: true);
      return;
    }
    state = const MembersState(loading: true);
    try {
      final members = await repository.fetchMembers();
      if (!mounted) return;
      await _reconcileCurrent(members);
      if (!mounted) return;
      state = MembersState(loaded: true, members: members);
    } on ApiException catch (error) {
      if (!mounted) return;
      state = MembersState(loaded: true, error: error.message);
    } catch (_) {
      if (!mounted) return;
      state = const MembersState(loaded: true, error: '加载成员失败，请稍后重试');
    }
  }

  Future<void> _reconcileCurrent(List<Member> members) async {
    Member? find(String? id) {
      if (id == null) return null;
      for (final member in members) {
        if (member.id == id) return member;
      }
      return null;
    }

    final server = find(serverCurrentMemberId?.call());
    final local = find(currentMember.state?.id);
    final target = server ?? local;
    if (target != null) {
      await _restoreCurrent(target.toCurrentMember());
      if (server == null) {
        // 本地有缓存但服务端未记录：后台补同步，失败不阻塞列表
        await _syncServerQuietly(target.id);
      }
      return;
    }

    if (currentMember.state != null) {
      await _clearCurrent();
    }
    if (members.length == 1) {
      // 只有一个成员时默认选中，避免空状态
      await _selectCurrent(members.single.toCurrentMember(), quiet: true);
    }
  }

  /// 显式切换当前成员：服务端同步失败时抛出异常，当前成员保持不变。
  Future<void> switchTo(Member member) async {
    await currentMember.select(member.toCurrentMember());
    onCurrentMemberChanged?.call(member.id);
  }

  Future<Member> create({
    required String name,
    String? relation,
    int? gender,
    String? birthDate,
    double? heightCm,
    double? weightKg,
    int? bloodType,
    bool? isManaged,
    EmergencyContact? emergencyContact,
    bool guardianConfirmed = false,
  }) async {
    final member = await repository.createMember(
      name: name,
      relation: relation,
      gender: gender,
      birthDate: birthDate,
      heightCm: heightCm,
      weightKg: weightKg,
      bloodType: bloodType,
      isManaged: isManaged,
      emergencyContact: emergencyContact,
      guardianConfirmed: guardianConfirmed,
    );
    if (!mounted) return member;
    state = MembersState(
      loaded: true,
      members: [...state.members, member],
    );
    if (currentMember.state == null) {
      await _selectCurrent(member.toCurrentMember(), quiet: true);
    }
    return member;
  }

  Future<Member> update(
    String id, {
    required String name,
    String? relation,
    int gender = 0,
    String? birthDate,
    double? heightCm,
    double? weightKg,
    int? bloodType,
    bool isManaged = false,
    EmergencyContact? emergencyContact,
    bool guardianConfirmed = false,
  }) async {
    final updated = await repository.updateMember(
      id: id,
      name: name,
      relation: relation,
      gender: gender,
      birthDate: birthDate,
      heightCm: heightCm,
      weightKg: weightKg,
      bloodType: bloodType,
      isManaged: isManaged,
      emergencyContact: emergencyContact,
      guardianConfirmed: guardianConfirmed,
    );
    if (mounted) {
      state = MembersState(
        loaded: state.loaded,
        members: state.members
            .map((member) => member.id == id ? updated : member)
            .toList(),
      );
    }
    if (currentMember.state?.id == id) {
      await _restoreCurrent(updated.toCurrentMember());
    }
    return updated;
  }

  Future<void> delete(String id) async {
    await repository.deleteMember(id);
    if (!mounted) return;
    final remaining = state.members.where((member) => member.id != id).toList();
    state = MembersState(loaded: state.loaded, members: remaining);
    if (currentMember.state?.id == id) {
      await _clearCurrent();
      if (remaining.isNotEmpty) {
        await _selectCurrent(remaining.first.toCurrentMember(), quiet: true);
      }
    }
  }

  Future<void> _restoreCurrent(CurrentMember member) async {
    await currentMember.restore(member);
    onCurrentMemberChanged?.call(member.id);
  }

  Future<void> _selectCurrent(
    CurrentMember member, {
    bool quiet = false,
  }) async {
    try {
      await currentMember.select(member);
    } catch (_) {
      if (!quiet) rethrow;
      await currentMember.restore(member);
    }
    onCurrentMemberChanged?.call(member.id);
  }

  Future<void> _clearCurrent() async {
    await currentMember.clear();
    onCurrentMemberChanged?.call(null);
  }

  Future<void> _syncServerQuietly(String memberId) async {
    try {
      await repository.setCurrentMember(memberId);
    } catch (_) {
      // 后台补偿同步失败保留本地选择；下次切换或启动会再次同步
    }
  }
}

final StateNotifierProvider<MembersController, MembersState>
    membersControllerProvider =
    StateNotifierProvider<MembersController, MembersState>((ref) {
  final userId = ref.watch(
    authControllerProvider.select((state) => state.user?.id),
  );
  return MembersController(
    repository: ref.watch(membersRepositoryProvider),
    currentMember: ref.read(currentMemberProvider.notifier),
    userId: userId,
    serverCurrentMemberId: () =>
        ref.read(authControllerProvider).user?.currentMemberId,
    onCurrentMemberChanged: (memberId) => ref
        .read(authControllerProvider.notifier)
        .setLocalCurrentMemberId(memberId),
  );
});
