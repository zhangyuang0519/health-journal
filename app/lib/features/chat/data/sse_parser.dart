import 'dart:convert';

import '../domain/chat_message.dart';
import '../domain/chat_stream_event.dart';
import '../domain/conversation.dart';

/// 解析后端 SSE 文本流（event: delta / done / error）。
/// 处理任意分块边界（包括一个事件被拆到多个 chunk）。
Stream<ChatStreamEvent> parseChatSse(Stream<String> input) async* {
  var buffer = '';

  await for (final chunk in input) {
    buffer = (buffer + chunk).replaceAll('\r\n', '\n');
    var boundary = buffer.indexOf('\n\n');
    while (boundary >= 0) {
      final block = buffer.substring(0, boundary);
      buffer = buffer.substring(boundary + 2);
      final event = parseChatSseBlock(block);
      if (event != null) yield event;
      boundary = buffer.indexOf('\n\n');
    }
  }

  final tail = buffer.trim();
  if (tail.isNotEmpty) {
    final event = parseChatSseBlock(tail);
    if (event != null) yield event;
  }
}

ChatStreamEvent? parseChatSseBlock(String block) {
  String? eventName;
  final dataLines = <String>[];
  for (final rawLine in block.split('\n')) {
    final line = rawLine.trimRight();
    if (line.startsWith('event:')) {
      eventName = line.substring(6).trim();
    } else if (line.startsWith('data:')) {
      dataLines.add(line.substring(5).trim());
    }
  }
  if (dataLines.isEmpty) return null;

  Map<String, dynamic>? json;
  try {
    final decoded = jsonDecode(dataLines.join('\n'));
    if (decoded is Map) {
      json = Map<String, dynamic>.from(decoded);
    }
  } catch (_) {
    return null;
  }
  if (json == null) return null;

  switch (eventName ?? 'message') {
    case 'delta':
      final content = json['content'];
      return content is String ? ChatDeltaEvent(content) : null;
    case 'done':
      final user = json['userMessage'];
      final assistant = json['assistantMessage'];
      final conversation = json['conversation'];
      if (user is Map && assistant is Map && conversation is Map) {
        return ChatDoneEvent(
          userMessage: ChatMessage.fromJson(Map<String, dynamic>.from(user)),
          assistantMessage:
              ChatMessage.fromJson(Map<String, dynamic>.from(assistant)),
          conversation:
              Conversation.fromJson(Map<String, dynamic>.from(conversation)),
        );
      }
      return null;
    case 'error':
      return ChatErrorEvent(
        code: json['code']?.toString() ?? 'AI_ERROR',
        message: json['message'] is String
            ? json['message'] as String
            : 'AI 服务暂时不可用，请稍后重试',
      );
    default:
      return null;
  }
}
