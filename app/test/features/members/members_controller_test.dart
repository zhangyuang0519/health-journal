import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/current_member/current_member.dart';
import 'package:health_journal/core/current_member/current_member_provider.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/features/members/application/members_controller.dart';
import 'package:health_journal/features/members/domain/member.dart';

import '../../helpers/fakes.dart';

const m1 = Member(id: '1', name: '王奶奶', relation: '奶奶');
const m2 = Member(id: '2', name: '小明', relation: '儿子');

class Harness {
  Harness({String? serverCurrentMemberId}) {
    repo = FakeMembersRepository();
    current = CurrentMemberController(
      store: store,
      userId: 'u1',
      repository: repo,
    );
    controller = MembersController(
      repository: repo,
      currentMember: current,
      userId: 'u1',
      serverCurrentMemberId: () => serverId,
      onCurrentMemberChanged: changed.add,
      autoLoad: false,
    );
    serverId = serverCurrentMemberId;
  }

  final store = InMemoryLocalStore();
  late final FakeMembersRepository repo;
  late final CurrentMemberController current;
  late final MembersController controller;
  final List<String?> changed = [];
  String? serverId;

  void dispose() {
    controller.dispose();
    current.dispose();
  }
}

void main() {
  group('MembersController（成员列表与当前成员对账）', () {
    test('load 优先采用服务端 currentMemberId 并同步本地', () async {
      final h = Harness(serverCurrentMemberId: '1');
      addTearDown(h.dispose);
      h.repo.members = [m1, m2];
      await h.current.restore(const CurrentMember(id: '2', name: '小明'));

      await h.controller.load();

      expect(h.controller.state.members.map((m) => m.id), ['1', '2']);
      expect(h.current.state?.id, '1');
      expect(h.current.state?.label, '王奶奶（奶奶）');
      expect(h.repo.setCurrentMemberCalls, isEmpty);
      expect(h.changed.last, '1');
    });

    test('无服务端记录时沿用有效本地缓存并后台补同步', () async {
      final h = Harness();
      addTearDown(h.dispose);
      h.repo.members = [m1, m2];
      await h.current.restore(const CurrentMember(id: '2', name: '小明'));

      await h.controller.load();

      expect(h.current.state?.id, '2');
      expect(h.repo.setCurrentMemberCalls, ['2']);
    });

    test('本地缓存失效（成员已删）时清空，只有一个成员则默认选中', () async {
      final h = Harness();
      addTearDown(h.dispose);
      h.repo.members = [m1];
      await h.current.restore(const CurrentMember(id: '99', name: '旧成员'));

      await h.controller.load();

      expect(h.current.state?.id, '1');
      expect(h.repo.setCurrentMemberCalls, ['1']);
    });

    test('多个成员且无当前成员时保持空，等待用户选择', () async {
      final h = Harness();
      addTearDown(h.dispose);
      h.repo.members = [m1, m2];

      await h.controller.load();

      expect(h.current.state, isNull);
      expect(h.repo.setCurrentMemberCalls, isEmpty);
    });

    test('load 失败时记录错误信息', () async {
      final h = Harness();
      addTearDown(h.dispose);
      h.repo.fetchError = const ApiException(
        code: 'NETWORK_ERROR',
        message: '网络连接失败，请检查网络后重试',
      );

      await h.controller.load();

      expect(h.controller.state.error, '网络连接失败，请检查网络后重试');
      expect(h.controller.state.members, isEmpty);
    });

    test('create 首个成员后自动设为当前成员并同步服务端', () async {
      final h = Harness();
      addTearDown(h.dispose);
      await h.controller.load();
      expect(h.controller.state.members, isEmpty);

      final created = await h.controller.create(name: '王奶奶', relation: '奶奶');

      expect(h.repo.createCalls.single['name'], '王奶奶');
      expect(h.controller.state.members.map((m) => m.id), [created.id]);
      expect(h.current.state?.id, created.id);
      expect(h.repo.setCurrentMemberCalls, [created.id]);
      expect(h.changed.last, created.id);
    });

    test('create 非首个成员不改变当前成员', () async {
      final h = Harness(serverCurrentMemberId: '1');
      addTearDown(h.dispose);
      h.repo.members = [m1];
      await h.controller.load();

      final created = await h.controller.create(name: '小明');

      expect(h.current.state?.id, '1');
      expect(h.controller.state.members, hasLength(2));
      expect(created.name, '小明');
      expect(h.repo.setCurrentMemberCalls, isEmpty);
    });

    test('update 同时更新列表与当前成员显示', () async {
      final h = Harness(serverCurrentMemberId: '1');
      addTearDown(h.dispose);
      h.repo.members = [m1];
      await h.controller.load();

      final updated = await h.controller.update(
        '1',
        name: '王阿姨',
        relation: '妈妈',
      );

      expect(updated.name, '王阿姨');
      expect(h.controller.state.members.single.name, '王阿姨');
      expect(h.current.state?.name, '王阿姨');
      expect(h.current.state?.label, '王阿姨（妈妈）');
      expect(h.repo.setCurrentMemberCalls, isEmpty);
    });

    test('delete 当前成员后清空并切到剩余第一个成员', () async {
      final h = Harness(serverCurrentMemberId: '1');
      addTearDown(h.dispose);
      h.repo.members = [m1, m2];
      await h.controller.load();

      await h.controller.delete('1');

      expect(h.repo.deleteCalls, ['1']);
      expect(h.controller.state.members.map((m) => m.id), ['2']);
      expect(h.current.state?.id, '2');
      expect(h.repo.setCurrentMemberCalls, ['2']);
      expect(h.changed, containsAllInOrder([null, '2']));
    });

    test('delete 非当前成员不改变当前成员', () async {
      final h = Harness(serverCurrentMemberId: '1');
      addTearDown(h.dispose);
      h.repo.members = [m1, m2];
      await h.controller.load();

      await h.controller.delete('2');

      expect(h.current.state?.id, '1');
      expect(h.controller.state.members.map((m) => m.id), ['1']);
      expect(h.repo.setCurrentMemberCalls, isEmpty);
    });

    test('switchTo 同步服务端并持久化；失败时保持原当前成员', () async {
      final h = Harness(serverCurrentMemberId: '1');
      addTearDown(h.dispose);
      h.repo.members = [m1, m2];
      await h.controller.load();

      await h.controller.switchTo(m2);
      expect(h.current.state?.id, '2');
      expect(h.repo.setCurrentMemberCalls, ['2']);
      expect(h.changed.last, '2');
      final stored = await h.store.getJson(CurrentMemberController.storageKey('u1'));
      expect(stored?['id'], '2');

      h.repo.setCurrentMemberError = const ApiException(
        code: 'NETWORK_ERROR',
        message: '网络连接失败，请检查网络后重试',
      );
      await expectLater(h.controller.switchTo(m1), throwsA(isA<ApiException>()));
      expect(h.current.state?.id, '2');
    });
  });
}
