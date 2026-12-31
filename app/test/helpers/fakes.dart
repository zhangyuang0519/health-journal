import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:health_journal/core/network/api_client.dart';
import 'package:health_journal/core/storage/local_store.dart';
import 'package:health_journal/core/storage/token_storage.dart';
import 'package:health_journal/features/auth/data/auth_repository.dart';
import 'package:health_journal/features/auth/domain/auth_models.dart';
import 'package:health_journal/features/members/data/members_repository.dart';
import 'package:health_journal/features/members/domain/member.dart';

class InMemoryLocalStore implements LocalStore {
  final Map<String, Object?> _values = {};

  Map<String, Object?> get debugValues => Map.unmodifiable(_values);

  @override
  Future<String?> getString(String key) async {
    final value = _values[key];
    return value is String ? value : null;
  }

  @override
  Future<void> setString(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<bool?> getBool(String key) async {
    final value = _values[key];
    return value is bool ? value : null;
  }

  @override
  Future<void> setBool(String key, bool value) async {
    _values[key] = value;
  }

  @override
  Future<Map<String, dynamic>?> getJson(String key) async {
    final value = _values[key];
    if (value is String) {
      try {
        final decoded = jsonDecode(value);
        return decoded is Map<String, dynamic> ? decoded : null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  @override
  Future<void> setJson(String key, Map<String, dynamic> value) async {
    _values[key] = jsonEncode(value);
  }

  @override
  Future<void> remove(String key) async {
    _values.remove(key);
  }
}

class FakeTokenStorage implements TokenStorage {
  FakeTokenStorage({this.accessToken, this.refreshToken});

  String? accessToken;
  String? refreshToken;

  @override
  Future<String?> readAccessToken() async => accessToken;

  @override
  Future<String?> readRefreshToken() async => refreshToken;

  @override
  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    this.accessToken = accessToken;
    this.refreshToken = refreshToken;
  }

  @override
  Future<void> clearTokens() async {
    accessToken = null;
    refreshToken = null;
  }
}

class FakeAuthRepository implements AuthRepository {
  @override
  ApiClient get apiClient => throw UnimplementedError('测试不使用真实 ApiClient');

  SendSmsResult smsResult = const SendSmsResult(
    sent: true,
    cooldownSeconds: 60,
    devCode: '123456',
  );
  AppUser me = const AppUser(id: '1', nickname: '测试用户');
  Object? sendSmsError;
  Object? verifyError;
  Object? fetchMeError;

  int sendSmsCalls = 0;
  int verifyCalls = 0;
  int fetchMeCalls = 0;
  int revokeCalls = 0;
  String? lastRevokedToken;

  @override
  Future<SendSmsResult> sendSmsCode(String phone) async {
    sendSmsCalls++;
    if (sendSmsError != null) {
      throw sendSmsError!;
    }
    return smsResult;
  }

  @override
  Future<LoginResult> verifySmsCode({
    required String phone,
    required String code,
  }) async {
    verifyCalls++;
    if (verifyError != null) {
      throw verifyError!;
    }
    return LoginResult(
      tokens: const AuthTokens(
        accessToken: 'access-1',
        refreshToken: 'refresh-1',
      ),
      user: me,
      isNewUser: true,
    );
  }

  @override
  Future<AppUser> fetchMe() async {
    fetchMeCalls++;
    if (fetchMeError != null) {
      throw fetchMeError!;
    }
    return me;
  }

  @override
  Future<void> revokeRefreshToken(String refreshToken) async {
    revokeCalls++;
    lastRevokedToken = refreshToken;
  }
}

class FakeMembersRepository implements MembersRepository {
  @override
  ApiClient get apiClient => throw UnimplementedError('测试不使用真实 ApiClient');

  List<Member> members = [];
  int fetchCalls = 0;
  int _nextId = 100;

  final List<String> setCurrentMemberCalls = [];
  final List<Map<String, Object?>> createCalls = [];
  final List<Map<String, Object?>> updateCalls = [];
  final List<String> deleteCalls = [];

  Object? fetchError;
  Object? createError;
  Object? updateError;
  Object? deleteError;
  Object? setCurrentMemberError;

  @override
  Future<List<Member>> fetchMembers() async {
    fetchCalls++;
    if (fetchError != null) throw fetchError!;
    return List.of(members);
  }

  @override
  Future<Member> createMember({
    required String name,
    String? relation,
    int? gender,
    bool? isManaged,
  }) async {
    createCalls.add({
      'name': name,
      'relation': relation,
      'gender': gender,
      'isManaged': isManaged,
    });
    if (createError != null) throw createError!;
    final normalizedRelation = relation?.trim();
    final member = Member(
      id: '${_nextId++}',
      name: name,
      relation: (normalizedRelation == null || normalizedRelation.isEmpty)
          ? null
          : normalizedRelation,
      gender: gender ?? 0,
      isManaged: isManaged ?? false,
    );
    members = [...members, member];
    return member;
  }

  @override
  Future<Member> updateMember({
    required String id,
    String? name,
    String? relation,
    int? gender,
    bool? isManaged,
  }) async {
    updateCalls.add({
      'id': id,
      'name': name,
      'relation': relation,
      'gender': gender,
      'isManaged': isManaged,
    });
    if (updateError != null) throw updateError!;
    final index = members.indexWhere((member) => member.id == id);
    final old = members[index];
    final normalizedRelation = relation?.trim();
    final updated = Member(
      id: id,
      name: name ?? old.name,
      relation: relation == null
          ? old.relation
          : ((normalizedRelation == null || normalizedRelation.isEmpty)
              ? null
              : normalizedRelation),
      gender: gender ?? old.gender,
      isManaged: isManaged ?? old.isManaged,
    );
    members = [...members]..[index] = updated;
    return updated;
  }

  @override
  Future<void> deleteMember(String id) async {
    deleteCalls.add(id);
    if (deleteError != null) throw deleteError!;
    members.removeWhere((member) => member.id == id);
  }

  @override
  Future<void> setCurrentMember(String memberId) async {
    setCurrentMemberCalls.add(memberId);
    if (setCurrentMemberError != null) throw setCurrentMemberError!;
  }
}

typedef FakeRouteHandler = FutureOr<ResponseBody> Function(
  RequestOptions options,
  String? body,
);

class FakeHttpAdapter implements HttpClientAdapter {
  FakeHttpAdapter(this.handler);

  final FakeRouteHandler handler;
  int callCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    callCount++;
    String? body;
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      body = utf8.decode(bytes);
    }
    return await handler(options, body);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody jsonResponse(int statusCode, Object? body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      'content-type': ['application/json; charset=utf-8'],
    },
  );
}

Dio createDioWithAdapter(FakeRouteHandler handler) {
  final dio = Dio(
    BaseOptions(
      baseUrl: 'http://test.local',
      headers: const {'Content-Type': 'application/json'},
    ),
  );
  dio.httpClientAdapter = FakeHttpAdapter(handler);
  return dio;
}

ApiClient createTestApiClient({
  required TokenStorage tokenStorage,
  required Future<void> Function() onSessionExpired,
  required FakeRouteHandler handler,
}) {
  final client = ApiClient(
    baseUrl: 'http://test.local',
    tokenStorage: tokenStorage,
    onSessionExpired: onSessionExpired,
  );
  final adapter = FakeHttpAdapter(handler);
  client.authDio.httpClientAdapter = adapter;
  client.dio.httpClientAdapter = adapter;
  return client;
}
