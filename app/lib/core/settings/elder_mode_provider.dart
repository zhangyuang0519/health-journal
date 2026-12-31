import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/local_store.dart';

/// 老人模式全局字号缩放倍数（通过 MediaQuery 的 TextScaler 生效，不写死字号）。
const double kElderTextScale = 1.4;

const String kElderModeStorageKey = 'settings.elder_mode';

class ElderModeController extends StateNotifier<bool> {
  ElderModeController(this._store) : super(false) {
    unawaited(load());
  }

  final LocalStore _store;

  Future<void> load() async {
    final saved = await _store.getBool(kElderModeStorageKey);
    if (saved != null && mounted) {
      state = saved;
    }
  }

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await _store.setBool(kElderModeStorageKey, enabled);
  }
}

final elderModeProvider = StateNotifierProvider<ElderModeController, bool>(
  (ref) => ElderModeController(ref.watch(localStoreProvider)),
);
