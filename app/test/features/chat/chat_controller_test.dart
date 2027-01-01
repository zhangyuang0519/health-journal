import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:health_journal/core/network/api_exception.dart';
import 'package:health_journal/features/chat/application/chat_controller.dart';
import 'package:health_journal/features/chat/domain/chat_cards.dart';
import 'package:health_journal/features/chat/domain/chat_message.dart';
import 'package:health_journal/features/chat/domain/chat_stream_event.dart';
import 'package:health_journal/features/chat/domain/conversation.dart';

import '../../helpers/fakes.dart';

Future<void> _flush() => Future<void>.delayed(const Duration(milliseconds: 1));

Conversation conv(String id, String memberId, {String? title}) => Conversation(
      id: id,
      memberId: memberId,
      title: title,
      createdAt: '2026-12-31T04:00:00.000Z',
      updatedAt: '2026-12-31T05:00:00.000Z',
    );

void main() {
  group('ChatController', () {
  test('done 事件后 sendMessage 立即完成（不依赖流关闭）', () async {
    final repo = FakeChatRepository();
    final sc = StreamController<ChatStreamEvent>();
    repo.onStream = (_, _) => sc.stream;
    final controller = ChatController(
      repository: repo,
      memberId: 'm1',
      autoLoad: false,
    );
    addTearDown(() async {
      await sc.close();
      controller.dispose();
    });
    await controller.load();
    final future = controller.sendMessage('hi');
    await _flush();
    final now = '2026-12-31T05:00:00.000Z';
    sc.add(
      ChatDoneEvent(
        userMessage: ChatMessage(id: '1', role: 1, content: 'hi', createdAt: now),
        assistantMessage:
            ChatMessage(id: '2', role: 2, content: 'ok', createdAt: now),
        conversation: conv('900', 'm1'),
      ),
    );
    final result = await future.timeout(const Duration(seconds: 1));
    expect(result, isNull);
    expect(controller.state.streaming, isFalse);
  });


    test('load 拉取最新会话并加载其历史消息', () async {
      final repo = FakeChatRepository()
        ..seedConversation(conv('10', 'm1', title: '最近血压'), [
          const ChatMessage(id: '1', role: 1, content: '血压高'),
          const ChatMessage(id: '2', role: 2, content: '先测血压'),
        ])
        ..seedConversation(conv('9', 'm1'));
      final controller = ChatController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);

      await controller.load();

      expect(controller.state.currentConversationId, '10');
      expect(controller.state.messages.map((m) => m.content), [
        '血压高',
        '先测血压',
      ]);
      expect(controller.state.conversations, hasLength(2));
    });

    test('load 空会话列表 / 失败时状态正确', () async {
      final repo = FakeChatRepository();
      final controller = ChatController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);

      await controller.load();
      expect(controller.state.loaded, isTrue);
      expect(controller.state.currentConversationId, isNull);

      repo.fetchConversationsError = const ApiException(
        code: 'NETWORK_ERROR',
        message: '网络连接失败，请检查网络后重试',
      );
      await controller.load();
      expect(controller.state.error, '网络连接失败，请检查网络后重试');
    });

    test('sendMessage 首次自动建会话，流式 delta 更新占位消息，done 落定并更新会话', () async {
      final repo = FakeChatRepository();
      final streamController = StreamController<ChatStreamEvent>();
      repo.onStream = (_, _) => streamController.stream;
      final controller = ChatController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(() async {
        await streamController.close();
        controller.dispose();
      });
      await controller.load();

      final future = controller.sendMessage('今天头疼');
      await _flush();

      expect(repo.createdConversationMembers, ['m1']);
      expect(repo.streamCalls.single['content'], '今天头疼');
      expect(controller.state.streaming, isTrue);
      expect(controller.state.messages, hasLength(2));
      expect(controller.state.messages[0].content, '今天头疼');
      expect(controller.state.messages[0].isUser, isTrue);
      expect(controller.state.messages[1].isAssistant, isTrue);
      expect(controller.state.messages[1].content, isEmpty);

      streamController.add(const ChatDeltaEvent('建议先'));
      await _flush();
      expect(controller.state.messages[1].content, '建议先');

      streamController.add(const ChatDeltaEvent('休息。'));
      await _flush();
      expect(controller.state.messages[1].content, '建议先休息。');

      final now = '2026-12-31T05:00:00.000Z';
      streamController.add(
        ChatDoneEvent(
          userMessage: ChatMessage(
            id: '101',
            role: 1,
            content: '今天头疼',
            createdAt: now,
          ),
          assistantMessage: ChatMessage(
            id: '102',
            role: 2,
            content: '建议先休息。',
            createdAt: now,
          ),
          conversation: conv('900', 'm1', title: '今天头疼'),
        ),
      );
      await streamController.close();
      final error = await future;

      expect(error, isNull);
      expect(controller.state.streaming, isFalse);
      expect(controller.state.messages.map((m) => m.id), ['101', '102']);
      expect(controller.state.messages[1].content, '建议先休息。');
      expect(controller.state.conversations.first.title, '今天头疼');
      expect(controller.state.currentConversationId, '900');
    });

    test('sendMessage 收到 error 事件或异常时回滚消息并返回错误提示', () async {
      final repo = FakeChatRepository();
      final streamController = StreamController<ChatStreamEvent>();
      repo.onStream = (_, _) => streamController.stream;
      final controller = ChatController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(() async {
        if (!streamController.isClosed) await streamController.close();
        controller.dispose();
      });
      await controller.load();

      final future = controller.sendMessage('今天头疼');
      await _flush();
      streamController.add(const ChatDeltaEvent('半句'));
      await _flush();
      streamController.add(
        const ChatErrorEvent(
          code: 'AI_SERVICE_ERROR',
          message: 'AI 服务暂时不可用，请稍后重试',
        ),
      );
      await streamController.close();
      final error = await future;

      expect(error, 'AI 服务暂时不可用，请稍后重试');
      expect(controller.state.streaming, isFalse);
      expect(controller.state.messages, isEmpty);
      expect(controller.state.error, 'AI 服务暂时不可用，请稍后重试');
      // 创建的空会话保留，下次发送可复用
      expect(controller.state.currentConversationId, isNotNull);

      repo.onStream = (_, _) => Stream<ChatStreamEvent>.error(
            const ApiException(
              code: 'NETWORK_ERROR',
              message: '网络连接失败，请检查网络后重试',
            ),
          );
      final secondError = await controller.sendMessage('再问一次');
      expect(secondError, '网络连接失败，请检查网络后重试');
      expect(controller.state.messages, isEmpty);
    });

    test('流式过程中重复发送被拒绝', () async {
      final repo = FakeChatRepository();
      final streamController = StreamController<ChatStreamEvent>();
      repo.onStream = (_, _) => streamController.stream;
      final controller = ChatController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(() async {
        await streamController.close();
        controller.dispose();
      });
      await controller.load();

      final first = controller.sendMessage('第一句');
      await _flush();
      final second = await controller.sendMessage('第二句');
      expect(second, '正在生成回答，请稍候');
      expect(repo.streamCalls, hasLength(1));

      streamController.add(
        const ChatErrorEvent(code: 'X', message: '停止'),
      );
      await streamController.close();
      await first;
    });

    test('newConversation 有消息时新建，当前会话为空时复用', () async {
      final repo = FakeChatRepository()
        ..seedConversation(conv('10', 'm1'), [
          const ChatMessage(id: '1', role: 1, content: 'hi'),
        ]);
      final controller = ChatController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.state.messages, hasLength(1));

      expect(await controller.newConversation(), isNull);
      expect(repo.createdConversationMembers, ['m1']);
      expect(controller.state.messages, isEmpty);
      expect(controller.state.currentConversationId, '900');

      // 当前会话仍为空：复用，不再新建
      expect(await controller.newConversation(), isNull);
      expect(repo.createdConversationMembers, ['m1']);
      expect(controller.state.currentConversationId, '900');
    });

    test('selectConversation 切换并加载消息；失败保留当前会话并记录错误', () async {
      final repo = FakeChatRepository()
        ..seedConversation(conv('10', 'm1'), [
          const ChatMessage(id: '1', role: 1, content: '会话一'),
        ])
        ..seedConversation(conv('9', 'm1'), [
          const ChatMessage(id: '2', role: 1, content: '会话二'),
        ]);
      final controller = ChatController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.state.currentConversationId, '10');

      await controller.selectConversation('9');
      expect(controller.state.currentConversationId, '9');
      expect(controller.state.messages.single.content, '会话二');

      repo.fetchMessagesError = const ApiException(
        code: 'NETWORK_ERROR',
        message: '网络连接失败，请检查网络后重试',
      );
      await controller.selectConversation('10');
      expect(controller.state.error, '网络连接失败，请检查网络后重试');
      expect(controller.state.currentConversationId, '9');
    });

    test('deleteConversation 删除当前会话后切到下一个并加载消息', () async {
      final repo = FakeChatRepository()
        ..seedConversation(conv('10', 'm1'), [
          const ChatMessage(id: '1', role: 1, content: '会话一'),
        ])
        ..seedConversation(conv('9', 'm1'), [
          const ChatMessage(id: '2', role: 1, content: '会话二'),
        ]);
      final controller = ChatController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.load();

      final error = await controller.deleteConversation('10');

      expect(error, isNull);
      expect(repo.deletedConversationIds, ['10']);
      expect(controller.state.conversations.map((c) => c.id), ['9']);
      expect(controller.state.currentConversationId, '9');
      expect(controller.state.messages.single.content, '会话二');
    });

    test('deleteConversation 删除非当前会话不影响当前；删除失败返回错误', () async {
      final repo = FakeChatRepository()
        ..seedConversation(conv('10', 'm1'), [
          const ChatMessage(id: '1', role: 1, content: '会话一'),
        ])
        ..seedConversation(conv('9', 'm1'), [
          const ChatMessage(id: '2', role: 1, content: '会话二'),
        ]);
      final controller = ChatController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.load();

      await controller.deleteConversation('9');
      expect(controller.state.currentConversationId, '10');
      expect(controller.state.messages.single.content, '会话一');

      repo.deleteConversationError = const ApiException(
        code: 'NETWORK_ERROR',
        message: '网络连接失败，请检查网络后重试',
      );
      expect(
        await controller.deleteConversation('10'),
        '网络连接失败，请检查网络后重试',
      );
    });

    test('confirm/dismissProfileProposal 更新对应消息的提议状态，失败返回错误', () async {
      final repo = FakeChatRepository()
        ..seedConversation(conv('10', 'm1'), [
          const ChatMessage(id: '1', role: 1, content: '我对青霉素过敏'),
          const ChatMessage(
            id: '2',
            role: 2,
            content: '已准备档案提议',
            profileProposals: [
              ProfileProposal(
                id: 'prop_1',
                itemType: 1,
                name: '青霉素',
                detail: {'reaction': '皮疹'},
              ),
              ProfileProposal(
                id: 'prop_2',
                itemType: 3,
                name: '氨氯地平',
              ),
            ],
          ),
        ]);
      final controller = ChatController(
        repository: repo,
        memberId: 'm1',
        autoLoad: false,
      );
      addTearDown(controller.dispose);
      await controller.load();

      final confirmError = await controller.confirmProfileProposal('2', 0);
      expect(confirmError, isNull);
      expect(repo.confirmProposalCalls.single, {
        'conversationId': '10',
        'messageId': '2',
        'index': 0,
      });
      expect(
        controller.state.messages[1].profileProposals[0].isConfirmed,
        isTrue,
      );
      expect(controller.state.messages[1].profileProposals[0].itemId, '500');

      final dismissError = await controller.dismissProfileProposal('2', 1);
      expect(dismissError, isNull);
      expect(repo.dismissProposalCalls.single, {
        'conversationId': '10',
        'messageId': '2',
        'index': 1,
      });
      expect(
        controller.state.messages[1].profileProposals[1].isDismissed,
        isTrue,
      );
      expect(
        controller.state.messages[1].profileProposals[0].isConfirmed,
        isTrue,
      );

      repo.confirmProposalError = const ApiException(
        code: 'PROFILE_PROPOSAL_DISMISSED',
        message: '该提议已忽略',
      );
      expect(
        await controller.confirmProfileProposal('2', 1),
        '该提议已忽略',
      );
      repo.dismissProposalError = StateError('boom');
      expect(
        await controller.dismissProfileProposal('2', 0),
        '操作失败，请稍后重试',
      );
    });
  });
}
