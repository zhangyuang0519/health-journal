import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../data/chat_repository.dart';
import '../domain/chat_message.dart';
import '../domain/chat_stream_event.dart';
import '../domain/conversation.dart';

const Object _unset = Object();

class ChatState {
  const ChatState({
    this.loading = false,
    this.loaded = false,
    this.conversations = const <Conversation>[],
    this.currentConversationId,
    this.messages = const <ChatMessage>[],
    this.streaming = false,
    this.error,
  });

  final bool loading;
  final bool loaded;
  final List<Conversation> conversations;
  final String? currentConversationId;
  final List<ChatMessage> messages;
  final bool streaming;
  final String? error;

  ChatState copyWith({
    bool? loading,
    bool? loaded,
    List<Conversation>? conversations,
    Object? currentConversationId = _unset,
    List<ChatMessage>? messages,
    bool? streaming,
    Object? error = _unset,
  }) {
    return ChatState(
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      conversations: conversations ?? this.conversations,
      currentConversationId: identical(currentConversationId, _unset)
          ? this.currentConversationId
          : currentConversationId as String?,
      messages: messages ?? this.messages,
      streaming: streaming ?? this.streaming,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}

/// 某个成员的 AI 会话与消息状态（按成员隔离）。
class ChatController extends StateNotifier<ChatState> {
  ChatController({
    required this.repository,
    required this.memberId,
    bool autoLoad = true,
  }) : super(ChatState(loading: autoLoad)) {
    if (autoLoad) {
      unawaited(load());
    }
  }

  final ChatRepository repository;
  final String memberId;

  Future<void> load() async {
    state = const ChatState(loading: true);
    try {
      final conversations = await repository.fetchConversations(memberId);
      if (!mounted) return;
      if (conversations.isEmpty) {
        state = const ChatState(loaded: true);
        return;
      }
      final current = conversations.first;
      final messages = await repository.fetchMessages(current.id);
      if (!mounted) return;
      state = ChatState(
        loaded: true,
        conversations: conversations,
        currentConversationId: current.id,
        messages: messages,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      state = ChatState(loaded: true, error: error.message);
    } catch (_) {
      if (!mounted) return;
      state = const ChatState(loaded: true, error: '加载会话失败，请稍后重试');
    }
  }

  /// 发送消息；流式事件更新助手消息。成功返回 null，失败返回错误提示。
  Future<String?> sendMessage(String content) async {
    final text = content.trim();
    if (text.isEmpty) return null;
    if (state.streaming) return '正在生成回答，请稍候';

    var conversations = [...state.conversations];
    String? conversationId = state.currentConversationId;
    final beforeMessages = [...state.messages];

    if (conversationId == null) {
      try {
        final created = await repository.createConversation(memberId);
        if (!mounted) return null;
        conversationId = created.id;
        conversations = [created, ...conversations];
        state = ChatState(
          loaded: true,
          conversations: conversations,
          currentConversationId: conversationId,
          messages: beforeMessages,
        );
      } on ApiException catch (error) {
        return error.message;
      } catch (_) {
        return '创建会话失败，请稍后重试';
      }
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final tempUser = ChatMessage(
      id: 'local-user-$stamp',
      role: 1,
      content: text,
      createdAt: now,
    );
    final tempAssistant = ChatMessage(
      id: 'local-assistant-$stamp',
      role: 2,
      content: '',
      createdAt: now,
    );
    state = ChatState(
      loaded: true,
      conversations: conversations,
      currentConversationId: conversationId,
      messages: [...beforeMessages, tempUser, tempAssistant],
      streaming: true,
    );

    var accumulated = '';
    String? failure;
    try {
      await for (final event in repository.streamMessage(conversationId, text)) {
        if (!mounted) return null;
        if (event is ChatDeltaEvent) {
          accumulated += event.content;
          final updated = state.messages
              .map(
                (message) => message.id == tempAssistant.id
                    ? ChatMessage(
                        id: message.id,
                        role: message.role,
                        content: accumulated,
                        createdAt: message.createdAt,
                      )
                    : message,
              )
              .toList();
          state = state.copyWith(messages: updated, streaming: true);
        } else if (event is ChatErrorEvent) {
          failure = event.message;
          break;
        } else if (event is ChatDoneEvent) {
          final finalMessages = [
            ...beforeMessages,
            event.userMessage,
            event.assistantMessage,
          ];
          final updatedConversations = [
            event.conversation,
            ...conversations.where((c) => c.id != conversationId),
          ];
          state = ChatState(
            loaded: true,
            conversations: updatedConversations,
            currentConversationId: conversationId,
            messages: finalMessages,
          );
          return null;
        }
      }
      failure ??= '连接中断，请稍后重试';
    } on ApiException catch (error) {
      failure = error.message;
    } catch (_) {
      failure = '发送失败，请稍后重试';
    }

    if (!mounted) return failure;
    state = ChatState(
      loaded: true,
      conversations: conversations,
      currentConversationId: conversationId,
      messages: beforeMessages,
      error: failure,
    );
    return failure;
  }

  /// 新建会话；当前会话仍为空时直接复用，避免产生空会话。
  Future<String?> newConversation() async {
    if (state.streaming) return '正在生成回答，请稍候';
    if (state.currentConversationId != null && state.messages.isEmpty) {
      return null;
    }
    try {
      final created = await repository.createConversation(memberId);
      if (!mounted) return null;
      state = ChatState(
        loaded: true,
        conversations: [created, ...state.conversations],
        currentConversationId: created.id,
        messages: const [],
      );
      return null;
    } on ApiException catch (error) {
      return error.message;
    } catch (_) {
      return '新建会话失败，请稍后重试';
    }
  }

  /// 确认“记入档案”提议；成功返回 null 并更新对应消息的提议状态。
  Future<String?> confirmProfileProposal(String messageId, int index) async {
    final conversationId = state.currentConversationId;
    if (conversationId == null) return '会话不存在';
    try {
      final updated = await repository.confirmProfileProposal(
        conversationId,
        messageId,
        index,
      );
      if (mounted) _replaceMessage(updated);
      return null;
    } on ApiException catch (error) {
      return error.message;
    } catch (_) {
      return '记入档案失败，请稍后重试';
    }
  }

  /// 忽略“记入档案”提议；成功返回 null 并更新对应消息的提议状态。
  Future<String?> dismissProfileProposal(String messageId, int index) async {
    final conversationId = state.currentConversationId;
    if (conversationId == null) return '会话不存在';
    try {
      final updated = await repository.dismissProfileProposal(
        conversationId,
        messageId,
        index,
      );
      if (mounted) _replaceMessage(updated);
      return null;
    } on ApiException catch (error) {
      return error.message;
    } catch (_) {
      return '操作失败，请稍后重试';
    }
  }

  void _replaceMessage(ChatMessage updated) {
    state = state.copyWith(
      messages: state.messages
          .map((message) => message.id == updated.id ? updated : message)
          .toList(),
    );
  }

  Future<void> selectConversation(String conversationId) async {
    if (state.streaming || conversationId == state.currentConversationId) {
      return;
    }
    state = state.copyWith(loading: true, error: null);
    try {
      final messages = await repository.fetchMessages(conversationId);
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        currentConversationId: conversationId,
        messages: messages,
        error: null,
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      state = state.copyWith(loading: false, error: error.message);
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(loading: false, error: '加载消息失败，请稍后重试');
    }
  }

  Future<String?> deleteConversation(String conversationId) async {
    if (state.streaming) return '正在生成回答，请稍候';
    try {
      await repository.deleteConversation(conversationId);
      if (!mounted) return null;
      final remaining = state.conversations
          .where((conversation) => conversation.id != conversationId)
          .toList();
      if (state.currentConversationId != conversationId) {
        state = state.copyWith(conversations: remaining, error: null);
        return null;
      }
      if (remaining.isEmpty) {
        state = ChatState(loaded: true, conversations: remaining);
        return null;
      }
      final next = remaining.first;
      state = ChatState(
        loaded: true,
        conversations: remaining,
        currentConversationId: next.id,
      );
      try {
        final messages = await repository.fetchMessages(next.id);
        if (mounted) state = state.copyWith(messages: messages);
      } on ApiException catch (error) {
        if (mounted) state = state.copyWith(error: error.message);
      } catch (_) {
        // 保留空消息区，用户可重新点选会话
      }
      return null;
    } on ApiException catch (error) {
      return error.message;
    } catch (_) {
      return '删除会话失败，请稍后重试';
    }
  }
}

final chatControllerProvider = StateNotifierProvider.autoDispose
    .family<ChatController, ChatState, String>((ref, memberId) {
  return ChatController(
    repository: ref.watch(chatRepositoryProvider),
    memberId: memberId,
  );
});
