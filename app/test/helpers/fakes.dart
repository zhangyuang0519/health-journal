import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:health_journal/core/network/api_client.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/core/storage/local_store.dart';
import 'package:health_journal/core/storage/token_storage.dart';
import 'package:health_journal/features/auth/data/auth_repository.dart';
import 'package:health_journal/features/auth/domain/auth_models.dart';
import 'package:health_journal/features/chat/data/chat_repository.dart';
import 'package:health_journal/features/chat/domain/chat_cards.dart';
import 'package:health_journal/features/chat/domain/chat_message.dart';
import 'package:health_journal/features/chat/domain/chat_stream_event.dart';
import 'package:health_journal/features/chat/domain/conversation.dart';
import 'package:health_journal/features/family/data/family_repository.dart';
import 'package:health_journal/features/family/domain/family_models.dart';
import 'package:health_journal/features/members/data/health_items_repository.dart';
import 'package:health_journal/features/members/data/members_repository.dart';
import 'package:health_journal/features/members/domain/health_item.dart';
import 'package:health_journal/features/members/domain/member.dart';
import 'package:health_journal/features/records/data/metrics_repository.dart';
import 'package:health_journal/features/records/data/ocr_media_picker.dart';
import 'package:health_journal/features/records/data/ocr_repository.dart';
import 'package:health_journal/features/records/data/records_repository.dart';
import 'package:health_journal/features/records/data/trend_repository.dart';
import 'package:health_journal/features/records/domain/metric.dart';
import 'package:health_journal/features/records/domain/ocr_task.dart';
import 'package:health_journal/features/records/domain/record.dart';
import 'package:health_journal/features/records/domain/trend.dart';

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
    String? birthDate,
    double? heightCm,
    double? weightKg,
    int? bloodType,
    bool? isManaged,
    EmergencyContact? emergencyContact,
    bool guardianConfirmed = false,
  }) async {
    createCalls.add({
      'name': name,
      'relation': relation,
      'gender': gender,
      'birthDate': birthDate,
      'heightCm': heightCm,
      'weightKg': weightKg,
      'bloodType': bloodType,
      'isManaged': isManaged,
      'emergencyContact': emergencyContact,
      'guardianConfirmed': guardianConfirmed,
    });
    if (createError != null) throw createError!;
    if (Member.isUnder14(birthDate) && !guardianConfirmed) {
      throw const ApiException(
        code: 'GUARDIAN_CONFIRM_REQUIRED',
        message: '未满 14 周岁儿童档案需先勾选监护人确认',
      );
    }
    final normalizedRelation = relation?.trim();
    final member = Member(
      id: '${_nextId++}',
      name: name,
      relation: (normalizedRelation == null || normalizedRelation.isEmpty)
          ? null
          : normalizedRelation,
      gender: gender ?? 0,
      birthDate: birthDate,
      heightCm: heightCm,
      weightKg: weightKg,
      bloodType: bloodType,
      isManaged: isManaged ?? false,
      isChild: Member.isUnder14(birthDate),
      emergencyContact: emergencyContact,
    );
    members = [...members, member];
    return member;
  }

  @override
  Future<Member> updateMember({
    required String id,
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
    updateCalls.add({
      'id': id,
      'name': name,
      'relation': relation,
      'gender': gender,
      'birthDate': birthDate,
      'heightCm': heightCm,
      'weightKg': weightKg,
      'bloodType': bloodType,
      'isManaged': isManaged,
      'emergencyContact': emergencyContact,
      'guardianConfirmed': guardianConfirmed,
    });
    if (updateError != null) throw updateError!;
    final index = members.indexWhere((member) => member.id == id);
    final normalizedRelation = relation?.trim();
    final updated = Member(
      id: id,
      name: name,
      relation: (normalizedRelation == null || normalizedRelation.isEmpty)
          ? null
          : normalizedRelation,
      gender: gender,
      birthDate: birthDate,
      heightCm: heightCm,
      weightKg: weightKg,
      bloodType: bloodType,
      isManaged: isManaged,
      isChild: Member.isUnder14(birthDate),
      emergencyContact: emergencyContact,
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

class FakeHealthItemsRepository implements HealthItemsRepository {
  @override
  ApiClient get apiClient => throw UnimplementedError('测试不使用真实 ApiClient');

  final Map<String, List<HealthItem>> itemsByMember = {};
  int fetchCalls = 0;
  int _nextId = 500;

  final List<Map<String, Object?>> createCalls = [];
  final List<Map<String, Object?>> updateCalls = [];
  final List<Map<String, String>> deleteCalls = [];

  Object? fetchError;
  Object? createError;
  Object? updateError;
  Object? deleteError;

  void seed(String memberId, List<HealthItem> items) {
    itemsByMember[memberId] = [...items];
  }

  @override
  Future<List<HealthItem>> fetchHealthItems(String memberId) async {
    fetchCalls++;
    if (fetchError != null) throw fetchError!;
    return [...(itemsByMember[memberId] ?? const <HealthItem>[])];
  }

  @override
  Future<HealthItem> createHealthItem(
    String memberId, {
    required int type,
    required String name,
    Map<String, dynamic>? detail,
    int status = 1,
    String? notedAt,
  }) async {
    createCalls.add({
      'memberId': memberId,
      'type': type,
      'name': name,
      'detail': detail,
      'status': status,
      'notedAt': notedAt,
    });
    if (createError != null) throw createError!;
    final item = HealthItem(
      id: '${_nextId++}',
      type: type,
      name: name,
      detail: detail == null ? null : Map<String, dynamic>.from(detail),
      status: status,
      notedAt: notedAt,
    );
    itemsByMember[memberId] = [...(itemsByMember[memberId] ?? const []), item];
    return item;
  }

  @override
  Future<HealthItem> updateHealthItem(
    String memberId,
    String itemId, {
    required int type,
    required String name,
    Map<String, dynamic>? detail,
    required int status,
    String? notedAt,
  }) async {
    updateCalls.add({
      'memberId': memberId,
      'itemId': itemId,
      'type': type,
      'name': name,
      'detail': detail,
      'status': status,
      'notedAt': notedAt,
    });
    if (updateError != null) throw updateError!;
    final items = [...(itemsByMember[memberId] ?? const <HealthItem>[])];
    final index = items.indexWhere((item) => item.id == itemId);
    final updated = HealthItem(
      id: itemId,
      type: type,
      name: name,
      detail: detail == null ? null : Map<String, dynamic>.from(detail),
      status: status,
      notedAt: notedAt,
    );
    if (index >= 0) {
      items[index] = updated;
    } else {
      items.add(updated);
    }
    itemsByMember[memberId] = items;
    return updated;
  }

  @override
  Future<void> deleteHealthItem(String memberId, String itemId) async {
    deleteCalls.add({'memberId': memberId, 'itemId': itemId});
    if (deleteError != null) throw deleteError!;
    itemsByMember[memberId] =
        (itemsByMember[memberId] ?? const <HealthItem>[])
            .where((item) => item.id != itemId)
            .toList();
  }
}

class FakeChatRepository implements ChatRepository {
  @override
  ApiClient get apiClient => throw UnimplementedError('测试不使用真实 ApiClient');

  List<Conversation> conversations = [];
  final Map<String, List<ChatMessage>> messagesByConversation = {};
  int _nextConversationId = 900;
  int _nextMessageId = 9000;

  int fetchConversationsCalls = 0;
  final List<String> fetchMessagesCalls = [];
  final List<String> createdConversationMembers = [];
  final List<String> deletedConversationIds = [];
  final List<Map<String, String>> streamCalls = [];
  final List<Map<String, Object>> confirmProposalCalls = [];
  final List<Map<String, Object>> dismissProposalCalls = [];

  Object? fetchConversationsError;
  Object? createConversationError;
  Object? deleteConversationError;
  Object? fetchMessagesError;
  Object? confirmProposalError;
  Object? dismissProposalError;

  Stream<ChatStreamEvent> Function(String conversationId, String content)?
      onStream;

  void seedConversation(Conversation conversation,
      [List<ChatMessage> messages = const []]) {
    conversations = [...conversations, conversation];
    messagesByConversation[conversation.id] = [...messages];
  }

  @override
  Future<List<Conversation>> fetchConversations(String memberId) async {
    fetchConversationsCalls++;
    if (fetchConversationsError != null) throw fetchConversationsError!;
    return conversations
        .where((conversation) => conversation.memberId == memberId)
        .toList();
  }

  @override
  Future<Conversation> createConversation(
    String memberId, {
    String? title,
  }) async {
    if (createConversationError != null) throw createConversationError!;
    createdConversationMembers.add(memberId);
    final now = DateTime.now().toUtc().toIso8601String();
    final conversation = Conversation(
      id: '${_nextConversationId++}',
      memberId: memberId,
      title: title,
      createdAt: now,
      updatedAt: now,
    );
    conversations = [conversation, ...conversations];
    messagesByConversation[conversation.id] = [];
    return conversation;
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    if (deleteConversationError != null) throw deleteConversationError!;
    deletedConversationIds.add(conversationId);
    conversations =
        conversations.where((c) => c.id != conversationId).toList();
    messagesByConversation.remove(conversationId);
  }

  @override
  Future<List<ChatMessage>> fetchMessages(String conversationId) async {
    fetchMessagesCalls.add(conversationId);
    if (fetchMessagesError != null) throw fetchMessagesError!;
    return [...(messagesByConversation[conversationId] ?? const [])];
  }

  @override
  Future<ChatMessage> confirmProfileProposal(
    String conversationId,
    String messageId,
    int index,
  ) async {
    confirmProposalCalls.add({
      'conversationId': conversationId,
      'messageId': messageId,
      'index': index,
    });
    if (confirmProposalError != null) throw confirmProposalError!;
    return _updateProposal(
      conversationId,
      messageId,
      index,
      (proposal) => ProfileProposal(
        id: proposal.id,
        itemType: proposal.itemType,
        name: proposal.name,
        detail: proposal.detail,
        status: 'confirmed',
        itemId: '500',
      ),
    );
  }

  @override
  Future<ChatMessage> dismissProfileProposal(
    String conversationId,
    String messageId,
    int index,
  ) async {
    dismissProposalCalls.add({
      'conversationId': conversationId,
      'messageId': messageId,
      'index': index,
    });
    if (dismissProposalError != null) throw dismissProposalError!;
    return _updateProposal(
      conversationId,
      messageId,
      index,
      (proposal) => ProfileProposal(
        id: proposal.id,
        itemType: proposal.itemType,
        name: proposal.name,
        detail: proposal.detail,
        status: 'dismissed',
        itemId: proposal.itemId,
      ),
    );
  }

  ChatMessage _updateProposal(
    String conversationId,
    String messageId,
    int index,
    ProfileProposal Function(ProfileProposal proposal) transform,
  ) {
    final list = messagesByConversation[conversationId] ?? const [];
    final target = list.firstWhere((message) => message.id == messageId);
    final proposals = [...target.profileProposals];
    proposals[index] = transform(proposals[index]);
    final updated = ChatMessage(
      id: target.id,
      role: target.role,
      content: target.content,
      createdAt: target.createdAt,
      intent: target.intent,
      isOffTopic: target.isOffTopic,
      model: target.model,
      promptTokens: target.promptTokens,
      completionTokens: target.completionTokens,
      latencyMs: target.latencyMs,
      redFlagHit: target.redFlagHit,
      quickReplies: target.quickReplies,
      quickRecordCards: target.quickRecordCards,
      profileProposals: proposals,
    );
    messagesByConversation[conversationId] = [
      for (final message in list)
        if (message.id == messageId) updated else message,
    ];
    return updated;
  }

  @override
  Stream<ChatStreamEvent> streamMessage(
    String conversationId,
    String content,
  ) {
    streamCalls.add({
      'conversationId': conversationId,
      'content': content,
    });
    final handler = onStream;
    if (handler != null) return handler(conversationId, content);
    return const Stream.empty();
  }

  ChatMessage makeMessage({
    required int role,
    required String content,
    String? id,
  }) {
    return ChatMessage(
      id: id ?? '${_nextMessageId++}',
      role: role,
      content: content,
      createdAt: '2026-12-31T05:00:00.000Z',
    );
  }
}

const Object _familyUnset = Object();

class FakeFamilyRepository implements FamilyRepository {
  @override
  ApiClient get apiClient => throw UnimplementedError('测试不使用真实 ApiClient');

  FamilyInfo? family;
  List<FamilyUser> users = [];
  Object? fetchError;
  Object? actionError;

  int fetchCurrentCalls = 0;
  int fetchUsersCalls = 0;
  final List<String> calls = [];
  final List<String> joinedCodes = [];
  final List<String> removedUserIds = [];
  final List<String> transferredUserIds = [];

  FamilyInfo get current =>
      family ??
      const FamilyInfo(
        id: '1',
        name: '我的家',
        myRole: FamilyRoles.owner,
        userCount: 1,
        memberCount: 0,
      );

  FamilyInfo _updated({
    Object? inviteCode = _familyUnset,
    Object? inviteCodeExpiresAt = _familyUnset,
    Object? dissolveRequestedAt = _familyUnset,
    Object? dissolveScheduledAt = _familyUnset,
    Object? myRole = _familyUnset,
    Object? userCount = _familyUnset,
  }) {
    final f = current;
    return FamilyInfo(
      id: f.id,
      name: f.name,
      myRole: identical(myRole, _familyUnset) ? f.myRole : myRole as int,
      inviteCode: identical(inviteCode, _familyUnset)
          ? f.inviteCode
          : inviteCode as String?,
      inviteCodeExpiresAt: identical(inviteCodeExpiresAt, _familyUnset)
          ? f.inviteCodeExpiresAt
          : inviteCodeExpiresAt as String?,
      dissolveRequestedAt: identical(dissolveRequestedAt, _familyUnset)
          ? f.dissolveRequestedAt
          : dissolveRequestedAt as String?,
      dissolveScheduledAt: identical(dissolveScheduledAt, _familyUnset)
          ? f.dissolveScheduledAt
          : dissolveScheduledAt as String?,
      userCount: identical(userCount, _familyUnset)
          ? f.userCount
          : userCount as int,
      memberCount: f.memberCount,
      maxUsers: f.maxUsers,
      maxMembers: f.maxMembers,
      createdAt: f.createdAt,
    );
  }

  @override
  Future<FamilyInfo> fetchCurrent() async {
    fetchCurrentCalls++;
    calls.add('fetchCurrent');
    if (fetchError != null) throw fetchError!;
    return current;
  }

  @override
  Future<List<FamilyUser>> fetchUsers() async {
    fetchUsersCalls++;
    calls.add('fetchUsers');
    if (fetchError != null) throw fetchError!;
    return [...users];
  }

  @override
  Future<void> generateInviteCode() async {
    calls.add('generateInviteCode');
    if (actionError != null) throw actionError!;
    family = _updated(
      inviteCode: '246810',
      inviteCodeExpiresAt: '2027-01-08T00:00:00.000Z',
    );
  }

  @override
  Future<void> joinFamily(String inviteCode) async {
    calls.add('joinFamily:$inviteCode');
    joinedCodes.add(inviteCode);
    if (actionError != null) throw actionError!;
  }

  @override
  Future<void> removeUser(String userId) async {
    calls.add('removeUser:$userId');
    removedUserIds.add(userId);
    if (actionError != null) throw actionError!;
    users = users.where((user) => user.userId != userId).toList();
  }

  @override
  Future<void> transferOwner(String userId) async {
    calls.add('transferOwner:$userId');
    transferredUserIds.add(userId);
    if (actionError != null) throw actionError!;
    users = [
      for (final user in users)
        FamilyUser(
          userId: user.userId,
          nickname: user.nickname,
          phoneMasked: user.phoneMasked,
          role: user.userId == userId
              ? FamilyRoles.owner
              : (user.isSelf ? FamilyRoles.manager : user.role),
          isSelf: user.isSelf,
          joinedAt: user.joinedAt,
        ),
    ];
    family = _updated(myRole: FamilyRoles.manager);
  }

  @override
  Future<void> requestDissolve() async {
    calls.add('requestDissolve');
    if (actionError != null) throw actionError!;
    family = _updated(
      dissolveRequestedAt: '2027-01-01T00:00:00.000Z',
      dissolveScheduledAt: '2027-01-08T00:00:00.000Z',
    );
  }

  @override
  Future<void> cancelDissolve() async {
    calls.add('cancelDissolve');
    if (actionError != null) throw actionError!;
    family = _updated(dissolveRequestedAt: null, dissolveScheduledAt: null);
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

class FakeRecordsRepository implements RecordsRepository {
  @override
  ApiClient get apiClient => throw UnimplementedError('测试不使用真实 ApiClient');

  final Map<String, List<HealthRecord>> recordsByMember = {};
  int fetchCalls = 0;
  int _nextId = 700;

  final List<Map<String, Object?>> createCalls = [];
  final List<Map<String, Object?>> updateCalls = [];
  final List<String> deleteCalls = [];
  final List<Map<String, Object?>> addItemCalls = [];
  final List<String> confirmCalls = [];

  Object? fetchError;
  Object? createError;
  Object? updateError;
  Object? deleteError;

  void seed(String memberId, List<HealthRecord> records) {
    recordsByMember[memberId] = [...records];
  }

  @override
  Future<List<HealthRecord>> fetchRecords(
    String memberId, {
    int? type,
    String? from,
    String? to,
  }) async {
    fetchCalls++;
    if (fetchError != null) throw fetchError!;
    return (recordsByMember[memberId] ?? const <HealthRecord>[])
        .where((record) => type == null || record.type == type)
        .toList();
  }

  @override
  Future<HealthRecord> fetchRecord(String recordId) async {
    for (final records in recordsByMember.values) {
      for (final record in records) {
        if (record.id == recordId) return record;
      }
    }
    throw const ApiException(
      code: 'RECORD_NOT_FOUND',
      message: '记录不存在',
    );
  }

  @override
  Future<HealthRecord> createRecord({
    required String memberId,
    required int type,
    String? title,
    required String occurredAt,
    String? facility,
    String? department,
    String? doctor,
    String? diagnosis,
    String? notes,
    int? source,
    Map<String, dynamic>? extra,
    List<Map<String, dynamic>>? items,
  }) async {
    createCalls.add({
      'memberId': memberId,
      'type': type,
      'title': title,
      'occurredAt': occurredAt,
      'facility': facility,
      'department': department,
      'doctor': doctor,
      'diagnosis': diagnosis,
      'notes': notes,
      'source': source,
      'extra': extra,
      'items': items,
    });
    if (createError != null) throw createError!;
    final recordId = '${_nextId++}';
    final recordItems = (items ?? const <Map<String, dynamic>>[])
        .map((item) => _itemFromPayload(item))
        .toList();
    final record = HealthRecord(
      id: recordId,
      memberId: memberId,
      type: type,
      title: title,
      occurredAt: DateTime.parse(occurredAt),
      facility: facility,
      department: department,
      doctor: doctor,
      diagnosis: diagnosis,
      notes: notes,
      source: source ?? 2,
      extra: extra == null ? null : Map<String, dynamic>.from(extra),
      items: recordItems,
    );
    recordsByMember[memberId] = [...(recordsByMember[memberId] ?? const []), record];
    return record;
  }

  @override
  Future<HealthRecord> updateRecord(
    String recordId,
    Map<String, dynamic> payload,
  ) async {
    updateCalls.add({'recordId': recordId, 'payload': payload});
    if (updateError != null) throw updateError!;
    for (final entry in recordsByMember.entries) {
      final records = [...entry.value];
      final index = records.indexWhere((record) => record.id == recordId);
      if (index < 0) continue;
      final existing = records[index];
      final itemsPayload = payload['items'];
      final updated = HealthRecord(
        id: existing.id,
        memberId: existing.memberId,
        type: existing.type,
        title: payload.containsKey('title')
            ? payload['title'] as String?
            : existing.title,
        occurredAt: payload.containsKey('occurredAt')
            ? DateTime.parse(payload['occurredAt'] as String)
            : existing.occurredAt,
        facility: payload.containsKey('facility')
            ? payload['facility'] as String?
            : existing.facility,
        department: payload.containsKey('department')
            ? payload['department'] as String?
            : existing.department,
        doctor: payload.containsKey('doctor')
            ? payload['doctor'] as String?
            : existing.doctor,
        diagnosis: payload.containsKey('diagnosis')
            ? payload['diagnosis'] as String?
            : existing.diagnosis,
        notes: payload.containsKey('notes')
            ? payload['notes'] as String?
            : existing.notes,
        source: existing.source,
        status: payload.containsKey('status')
            ? (payload['status'] as num).toInt()
            : existing.status,
        extra: payload.containsKey('extra')
            ? (payload['extra'] == null
                ? null
                : Map<String, dynamic>.from(payload['extra'] as Map))
            : existing.extra,
        items: itemsPayload is List
            ? itemsPayload
                .whereType<Map>()
                .map((e) => _itemFromPayload(Map<String, dynamic>.from(e)))
                .toList()
            : existing.items,
      );
      records[index] = updated;
      recordsByMember[entry.key] = records;
      return updated;
    }
    throw const ApiException(code: 'RECORD_NOT_FOUND', message: '记录不存在');
  }

  @override
  Future<void> deleteRecord(String recordId) async {
    deleteCalls.add(recordId);
    if (deleteError != null) throw deleteError!;
    for (final entry in recordsByMember.entries) {
      recordsByMember[entry.key] =
          entry.value.where((record) => record.id != recordId).toList();
    }
  }

  @override
  Future<RecordItem> addRecordItem(
    String recordId,
    Map<String, dynamic> item,
  ) async {
    addItemCalls.add({'recordId': recordId, 'item': item});
    final created = _itemFromPayload(item);
    for (final entry in recordsByMember.entries) {
      final records = [...entry.value];
      final index = records.indexWhere((record) => record.id == recordId);
      if (index < 0) continue;
      final existing = records[index];
      records[index] = HealthRecord(
        id: existing.id,
        memberId: existing.memberId,
        type: existing.type,
        title: existing.title,
        occurredAt: existing.occurredAt,
        facility: existing.facility,
        department: existing.department,
        doctor: existing.doctor,
        diagnosis: existing.diagnosis,
        notes: existing.notes,
        source: existing.source,
        status: existing.status,
        extra: existing.extra,
        items: [...existing.items, created],
      );
      recordsByMember[entry.key] = records;
      return created;
    }
    return created;
  }

  @override
  Future<HealthRecord> confirmRecord(String recordId) async {
    confirmCalls.add(recordId);
    final record = await fetchRecord(recordId);
    for (final entry in recordsByMember.entries) {
      final records = [...entry.value];
      final index = records.indexWhere((r) => r.id == recordId);
      if (index < 0) continue;
      final existing = records[index];
      final updated = HealthRecord(
        id: existing.id,
        memberId: existing.memberId,
        type: existing.type,
        title: existing.title,
        occurredAt: existing.occurredAt,
        facility: existing.facility,
        department: existing.department,
        doctor: existing.doctor,
        diagnosis: existing.diagnosis,
        notes: existing.notes,
        source: existing.source,
        status: 2,
        extra: existing.extra,
        items: existing.items,
      );
      records[index] = updated;
      recordsByMember[entry.key] = records;
      return updated;
    }
    return record;
  }

  RecordItem _itemFromPayload(Map<String, dynamic> item) {
    final valueNum = (item['valueNum'] as num?)?.toDouble();
    final refMin = (item['refMin'] as num?)?.toDouble();
    final refMax = (item['refMax'] as num?)?.toDouble();
    return RecordItem(
      id: '${_nextId++}',
      metricId: item['metricId']?.toString(),
      rawName: item['rawName'] as String?,
      name: item['name'] as String? ?? '',
      category: item['category'] as String?,
      valueNum: valueNum,
      valueText: item['valueText'] as String?,
      unit: item['unit'] as String?,
      refMin: refMin,
      refMax: refMax,
      refText: item['refText'] as String?,
      flag: item['flag'] != null
          ? (item['flag'] as num).toInt()
          : computeRecordFlag(valueNum, refMin, refMax),
    );
  }
}

class FakeMetricsRepository implements MetricsRepository {
  @override
  ApiClient get apiClient => throw UnimplementedError('测试不使用真实 ApiClient');

  List<Metric> metrics = [];
  int searchCalls = 0;
  final List<String> queries = [];
  Object? searchError;

  @override
  Future<List<Metric>> searchMetrics(String query, {int limit = 20}) async {
    searchCalls++;
    queries.add(query);
    if (searchError != null) throw searchError!;
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return metrics.take(limit).toList();
    final exact = <Metric>[];
    final contains = <Metric>[];
    for (final metric in metrics) {
      final terms = [metric.code, metric.name, ...metric.aliases]
          .map((term) => term.toLowerCase());
      if (terms.any((term) => term == q)) {
        exact.add(metric);
      } else if (terms.any((term) => term.contains(q))) {
        contains.add(metric);
      }
    }
    return [...exact, ...contains].take(limit).toList();
  }

  @override
  Future<Metric?> findByCode(String code) async {
    for (final metric in metrics) {
      if (metric.code == code) return metric;
    }
    return null;
  }
}

class FakeOcrRepository implements OcrRepository {
  @override
  ApiClient get apiClient => throw UnimplementedError('测试不使用真实 ApiClient');

  UploadTicket ticket = const UploadTicket(
    ossKey: 'uploads/1/1/file.pdf',
    uploadUrl: 'http://upload.local/put',
    method: 'PUT',
    mime: 'application/pdf',
    expiresInSeconds: 900,
    maxSizeBytes: 10 * 1024 * 1024,
  );
  UploadedFile uploadedFile = const UploadedFile(
    id: '55',
    ossKey: 'uploads/1/1/file.pdf',
    mime: 'application/pdf',
    sizeBytes: 10,
    sha256: 'abc',
  );
  OcrTask taskToCreate = const OcrTask(
    id: '88',
    memberId: '1',
    recordType: 1,
    status: OcrStatuses.pending,
  );
  OcrTask? fetchTaskResult;
  List<OcrTask> fetchTaskResults = [];

  Object? ticketError;
  Object? uploadError;
  Object? completeError;
  Object? createTaskError;
  Object? fetchError;

  final List<Map<String, Object?>> ticketCalls = [];
  final List<Map<String, Object?>> uploadCalls = [];
  final List<Map<String, Object?>> completeCalls = [];
  final List<Map<String, Object?>> createTaskCalls = [];
  final List<String> fetchTaskCalls = [];
  int _fetchCount = 0;

  @override
  Future<UploadTicket> requestUploadTicket(
    String memberId, {
    required String fileName,
    String? mime,
    required int sizeBytes,
  }) async {
    ticketCalls.add({
      'memberId': memberId,
      'fileName': fileName,
      'mime': mime,
      'sizeBytes': sizeBytes,
    });
    if (ticketError != null) throw ticketError!;
    return ticket;
  }

  @override
  Future<void> uploadToPresignedUrl(
    String uploadUrl,
    Uint8List bytes, {
    required String mime,
    void Function(int sent, int total)? onProgress,
  }) async {
    uploadCalls.add({
      'uploadUrl': uploadUrl,
      'bytes': bytes.length,
      'mime': mime,
    });
    onProgress?.call(bytes.length, bytes.length);
    if (uploadError != null) throw uploadError!;
  }

  @override
  Future<UploadedFile> completeUpload(String memberId, String ossKey) async {
    completeCalls.add({'memberId': memberId, 'ossKey': ossKey});
    if (completeError != null) throw completeError!;
    return uploadedFile;
  }

  @override
  Future<OcrTask> createTask({
    required String memberId,
    required List<String> fileIds,
    required int recordType,
  }) async {
    createTaskCalls.add({
      'memberId': memberId,
      'fileIds': fileIds,
      'recordType': recordType,
    });
    if (createTaskError != null) throw createTaskError!;
    return taskToCreate;
  }

  @override
  Future<OcrTask> fetchTask(String taskId) async {
    fetchTaskCalls.add(taskId);
    if (fetchError != null) throw fetchError!;
    if (fetchTaskResults.isNotEmpty) {
      final index = _fetchCount < fetchTaskResults.length
          ? _fetchCount
          : fetchTaskResults.length - 1;
      _fetchCount++;
      return fetchTaskResults[index];
    }
    return fetchTaskResult ??
        const OcrTask(
          id: '88',
          memberId: '1',
          recordType: 1,
          status: OcrStatuses.success,
          result: OcrTaskResult(recordType: 1),
        );
  }
}

class FakeOcrMediaPicker implements OcrMediaPicker {
  PickedOcrFile? imageResult;
  PickedOcrFile? documentResult;
  final List<bool> pickImageCalls = [];
  int pickDocumentCalls = 0;
  Object? error;

  @override
  Future<PickedOcrFile?> pickImage({required bool fromCamera}) async {
    pickImageCalls.add(fromCamera);
    if (error != null) throw error!;
    return imageResult;
  }

  @override
  Future<PickedOcrFile?> pickDocument() async {
    pickDocumentCalls++;
    if (error != null) throw error!;
    return documentResult;
  }
}

class FakeTrendRepository implements TrendRepository {
  @override
  ApiClient get apiClient => throw UnimplementedError('测试不使用真实 ApiClient');

  final Map<String, List<TrendMetricSummary>> metricsByMember = {};
  final Map<String, TrendSeries> seriesByKey = {};
  final Map<String, Object> seriesErrors = {};
  Object? metricsError;
  int metricsCalls = 0;
  int seriesCalls = 0;
  final List<String> seriesRequests = [];

  static String _key(String memberId, String code) => '$memberId:$code';

  void seedMetrics(String memberId, List<TrendMetricSummary> metrics) {
    metricsByMember[memberId] = [...metrics];
  }

  void seedSeries(String memberId, TrendSeries series) {
    seriesByKey[_key(memberId, series.code)] = series;
  }

  @override
  Future<List<TrendMetricSummary>> fetchTrendMetrics(String memberId) async {
    metricsCalls++;
    if (metricsError != null) throw metricsError!;
    return metricsByMember[memberId] ?? const [];
  }

  @override
  Future<TrendSeries> fetchSeries(String memberId, String code) async {
    seriesCalls++;
    seriesRequests.add(_key(memberId, code));
    final error = seriesErrors[code];
    if (error != null) throw error;
    final series = seriesByKey[_key(memberId, code)];
    if (series == null) {
      return TrendSeries(code: code, name: code);
    }
    return series;
  }
}
