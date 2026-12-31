import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';

/// 非敏感本地 KV 存储（设置、同意缓存、当前成员缓存等）。
/// 令牌等敏感信息走 TokenStorage（安全存储），不放这里。
abstract class LocalStore {
  Future<String?> getString(String key);

  Future<void> setString(String key, String value);

  Future<bool?> getBool(String key);

  Future<void> setBool(String key, bool value);

  Future<Map<String, dynamic>?> getJson(String key);

  Future<void> setJson(String key, Map<String, dynamic> value);

  Future<void> remove(String key);
}

class HiveLocalStore implements LocalStore {
  HiveLocalStore(this._box);

  final Box<dynamic> _box;

  static Future<HiveLocalStore> open() async {
    await Hive.initFlutter();
    final box = await Hive.openBox<dynamic>('health_journal');
    return HiveLocalStore(box);
  }

  @override
  Future<String?> getString(String key) async {
    final value = _box.get(key);
    return value is String ? value : null;
  }

  @override
  Future<void> setString(String key, String value) => _box.put(key, value);

  @override
  Future<bool?> getBool(String key) async {
    final value = _box.get(key);
    return value is bool ? value : null;
  }

  @override
  Future<void> setBool(String key, bool value) => _box.put(key, value);

  @override
  Future<Map<String, dynamic>?> getJson(String key) async {
    final value = _box.get(key);
    if (value is String) {
      try {
        final decoded = jsonDecode(value);
        return decoded is Map<String, dynamic> ? decoded : null;
      } catch (_) {
        return null;
      }
    }
    if (value is Map) {
      try {
        final decoded = jsonDecode(jsonEncode(value));
        return decoded is Map<String, dynamic> ? decoded : null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  @override
  Future<void> setJson(String key, Map<String, dynamic> value) =>
      _box.put(key, jsonEncode(value));

  @override
  Future<void> remove(String key) => _box.delete(key);
}

/// 在 main() 里用 HiveLocalStore 覆盖；测试里可用内存实现覆盖。
final localStoreProvider = Provider<LocalStore>(
  (ref) => throw UnimplementedError('localStoreProvider 需在 main() 中 override'),
);
