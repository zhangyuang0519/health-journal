import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_exception.dart';
import '../domain/chat_message.dart';
import '../domain/chat_stream_event.dart';
import '../domain/conversation.dart';
import 'sse_parser.dart';

/// AI 会话 / 消息接口（设计文档 4.8：/conversations）。
class ChatRepository {
  ChatRepository({required this.apiClient});

  final ApiClient apiClient;

  Future<List<Conversation>> fetchConversations(String memberId) async {
    try {
      final response = await apiClient.dio.get<Object?>(
        '/conversations',
        queryParameters: {'member_id': memberId},
      );
      return apiDataList(response.data).map(Conversation.fromJson).toList();
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<Conversation> createConversation(
    String memberId, {
    String? title,
  }) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/conversations',
        data: {'member_id': memberId, 'title': ?title},
      );
      return Conversation.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<void> deleteConversation(String conversationId) async {
    try {
      await apiClient.dio.delete<Object?>('/conversations/$conversationId');
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  Future<List<ChatMessage>> fetchMessages(String conversationId) async {
    try {
      final response = await apiClient.dio.get<Object?>(
        '/conversations/$conversationId/messages',
      );
      return apiDataList(response.data).map(ChatMessage.fromJson).toList();
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 确认“记入档案”提议（服务端按保存的提议写入健康档案并返回更新后的消息）。
  Future<ChatMessage> confirmProfileProposal(
    String conversationId,
    String messageId,
    int index,
  ) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/conversations/$conversationId/messages/$messageId'
        '/profile-proposals/$index/confirm',
      );
      return ChatMessage.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 忽略“记入档案”提议。
  Future<ChatMessage> dismissProfileProposal(
    String conversationId,
    String messageId,
    int index,
  ) async {
    try {
      final response = await apiClient.dio.post<Object?>(
        '/conversations/$conversationId/messages/$messageId'
        '/profile-proposals/$index/dismiss',
      );
      return ChatMessage.fromJson(apiDataMap(response.data));
    } on DioException catch (error) {
      throw ApiException.fromDioException(error);
    }
  }

  /// 发送消息并消费 SSE 流（delta / done / error）。
  Stream<ChatStreamEvent> streamMessage(
    String conversationId,
    String content,
  ) async* {
    Response<ResponseBody> response;
    try {
      response = await apiClient.dio.post<ResponseBody>(
        '/conversations/$conversationId/messages',
        data: {'content': content},
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: const Duration(minutes: 2),
          sendTimeout: const Duration(seconds: 15),
        ),
      );
    } on DioException catch (error) {
      throw await _mapStreamError(error);
    }

    final body = response.data;
    if (body == null) {
      throw const ApiException(
        code: 'INVALID_RESPONSE',
        message: '服务返回数据格式异常',
      );
    }
    yield* parseChatSse(utf8.decoder.bind(body.stream));
  }

  Future<ApiException> _mapStreamError(DioException error) async {
    final data = error.response?.data;
    final statusCode = error.response?.statusCode;
    if (data is ResponseBody) {
      try {
        final bytes = <int>[];
        await for (final chunk in data.stream) {
          bytes.addAll(chunk);
        }
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is Map) {
          final code = decoded['code'];
          final message = decoded['message'];
          return ApiException(
            code: code is String ? code : 'HTTP_${statusCode ?? 0}',
            message: message is String && message.isNotEmpty
                ? message
                : '请求失败，请稍后重试',
            statusCode: statusCode,
          );
        }
      } catch (_) {
        // 回退到通用映射
      }
    }
    return ApiException.fromDioException(error);
  }
}

final Provider<ChatRepository> chatRepositoryProvider = Provider<ChatRepository>(
  (ref) => ChatRepository(apiClient: ref.watch(apiClientProvider)),
);
