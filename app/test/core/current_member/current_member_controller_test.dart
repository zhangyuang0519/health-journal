import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/current_member/current_member.dart';
import 'package:health_journal/core/current_member/current_member_provider.dart';

import '../../helpers/fakes.dart';

void main() {
  group('CurrentMemberController（当前成员）', () {
    test('select 会持久化，同账号重新创建后可恢复', () async {
      final store = InMemoryLocalStore();
      final first = CurrentMemberController(store: store, userId: 'u1');
      addTearDown(first.dispose);
      await first.load();

      await first.select(
        const CurrentMember(id: 'm1', name: '王奶奶', relation: '奶奶'),
      );
      expect(first.state?.id, 'm1');
      expect(first.state?.label, '王奶奶（奶奶）');

      final second = CurrentMemberController(store: store, userId: 'u1');
      addTearDown(second.dispose);
      await second.load();
      expect(second.state?.id, 'm1');
      expect(second.state?.label, '王奶奶（奶奶）');
    });

    test('不同账号的当前成员互相隔离', () async {
      final store = InMemoryLocalStore();
      final u1 = CurrentMemberController(store: store, userId: 'u1');
      final u2 = CurrentMemberController(store: store, userId: 'u2');
      addTearDown(u1.dispose);
      addTearDown(u2.dispose);
      await u1.load();
      await u2.load();

      await u1.select(const CurrentMember(id: 'm1', name: '小明'));
      expect(u1.state?.id, 'm1');
      expect(u2.state, isNull);

      await u2.load();
      expect(u2.state, isNull);
    });

    test('clear 清空内存状态与持久化记录', () async {
      final store = InMemoryLocalStore();
      final first = CurrentMemberController(store: store, userId: 'u1');
      addTearDown(first.dispose);
      await first.load();
      await first.select(const CurrentMember(id: 'm1', name: '王奶奶'));

      await first.clear();
      expect(first.state, isNull);

      final second = CurrentMemberController(store: store, userId: 'u1');
      addTearDown(second.dispose);
      await second.load();
      expect(second.state, isNull);
    });

    test('userId 为空时不读取也不写入本地存储', () async {
      final store = InMemoryLocalStore();
      final controller = CurrentMemberController(store: store, userId: null);
      addTearDown(controller.dispose);
      await controller.load();
      await controller.select(const CurrentMember(id: 'm1', name: '小明'));

      expect(controller.state?.id, 'm1');
      expect(store.debugValues, isEmpty);
    });
  });
}
