import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/settings/elder_mode_provider.dart';

import '../../helpers/fakes.dart';

void main() {
  group('ElderModeController（老人模式）', () {
    test('默认关闭；切换后持久化，重新加载可恢复', () async {
      final store = InMemoryLocalStore();
      final controller = ElderModeController(store);
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.state, isFalse);

      await controller.setEnabled(true);
      expect(controller.state, isTrue);
      expect(await store.getBool(kElderModeStorageKey), isTrue);

      final restored = ElderModeController(store);
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.state, isTrue);
    });

    test('老人模式字号缩放倍数为 1.4', () {
      expect(kElderTextScale, 1.4);
    });
  });
}
