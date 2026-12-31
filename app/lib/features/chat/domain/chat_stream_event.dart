import 'chat_message.dart';
import 'conversation.dart';

sealed class ChatStreamEvent {
  const ChatStreamEvent();
}

class ChatDeltaEvent extends ChatStreamEvent {
  const ChatDeltaEvent(this.content);

  final String content;
}

class ChatDoneEvent extends ChatStreamEvent {
  const ChatDoneEvent({
    required this.userMessage,
    required this.assistantMessage,
    required this.conversation,
  });

  final ChatMessage userMessage;
  final ChatMessage assistantMessage;
  final Conversation conversation;
}

class ChatErrorEvent extends ChatStreamEvent {
  const ChatErrorEvent({required this.code, required this.message});

  final String code;
  final String message;
}
