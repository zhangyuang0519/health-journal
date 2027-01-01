import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/current_member/current_member.dart';
import '../../../core/current_member/current_member_provider.dart';
import '../../../core/storage/local_store.dart';
import '../../members/application/health_items_controller.dart';
import '../../members/presentation/member_switcher.dart';
import '../../records/domain/record_prefill.dart';
import '../application/chat_controller.dart';
import '../domain/chat_cards.dart';
import '../domain/chat_message.dart';
import '../domain/conversation.dart';

/// AI 健康问答页：
/// 顶部当前成员横幅 + 成员切换；会话历史；SSE 流式渲染；草稿自动保存；
/// 红旗命中顶部 120 横幅；偏题第 4 次起的健康问题快捷卡片；
/// 每条 AI 回答带「AI 生成，仅供参考」标识与固定免责声明。
class ChatPage extends ConsumerWidget {
  const ChatPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(currentMemberProvider);
    if (current == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('AI 健康助手')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.person_search_outlined, size: 56),
                const SizedBox(height: 12),
                const Text('请先选择或添加一位健康成员'),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('chat_select_member_button'),
                  onPressed: () => showMemberSwitcherSheet(context, ref),
                  child: const Text('选择成员'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return _ChatView(key: ValueKey(current.id), member: current);
  }
}

class _ChatView extends ConsumerStatefulWidget {
  const _ChatView({super.key, required this.member});

  final CurrentMember member;

  @override
  ConsumerState<_ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends ConsumerState<_ChatView> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  late final String _draftKey;
  bool _sending = false;
  String _lastSignature = '';
  String? _proposalBusyKey;

  @override
  void initState() {
    super.initState();
    _draftKey = 'chat_draft:${widget.member.id}';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_loadDraft());
    });
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadDraft() async {
    final draft = await ref.read(localStoreProvider).getJson(_draftKey);
    if (!mounted || draft == null) return;
    final text = draft['text'];
    if (text is String && _inputController.text.isEmpty) {
      _inputController.text = text;
      setState(() {});
    }
  }

  Future<void> _saveDraft() async {
    final store = ref.read(localStoreProvider);
    final text = _inputController.text;
    if (text.trim().isEmpty) {
      await store.remove(_draftKey);
      return;
    }
    await store.setJson(_draftKey, {'text': text});
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _send() async {
    if (_sending) return;
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    final controller = ref.read(
      chatControllerProvider(widget.member.id).notifier,
    );
    setState(() => _sending = true);
    final error = await controller.sendMessage(text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (error == null) {
      _inputController.clear();
      await ref.read(localStoreProvider).remove(_draftKey);
    } else {
      unawaited(_saveDraft());
      _showMessage(error);
    }
  }

  void _sendQuickReply(String question) {
    if (_sending) return;
    _inputController.text = question;
    _inputController.selection = TextSelection.collapsed(
      offset: question.length,
    );
    setState(() {});
    unawaited(_send());
  }

  /// 点击快捷记录卡片：跳转对应录入表单并预填内容（有草稿时表单优先用草稿）。
  void _openQuickRecordCard(QuickRecordCard card) {
    final prefill = RecordPrefill.fromQuickRecordCard(card);
    unawaited(
      context.push('/records/new?type=${card.recordType}', extra: prefill),
    );
  }

  Future<void> _confirmProposal(ChatMessage message, int index) async {
    if (_proposalBusyKey != null) return;
    final key = '${message.id}:$index';
    setState(() => _proposalBusyKey = key);
    final controller = ref.read(
      chatControllerProvider(widget.member.id).notifier,
    );
    final error = await controller.confirmProfileProposal(message.id, index);
    if (!mounted) return;
    setState(() => _proposalBusyKey = null);
    if (error != null) {
      _showMessage(error);
      return;
    }
    ref.invalidate(healthItemsControllerProvider(widget.member.id));
    _showMessage('已记入健康档案');
  }

  Future<void> _dismissProposal(ChatMessage message, int index) async {
    if (_proposalBusyKey != null) return;
    final key = '${message.id}:$index';
    setState(() => _proposalBusyKey = key);
    final controller = ref.read(
      chatControllerProvider(widget.member.id).notifier,
    );
    final error = await controller.dismissProfileProposal(message.id, index);
    if (!mounted) return;
    setState(() => _proposalBusyKey = null);
    if (error != null) {
      _showMessage(error);
    }
  }

  Future<void> _confirmDeleteConversation(
    BuildContext sheetContext,
    Conversation conversation,
  ) async {
    final confirmed = await showDialog<bool>(
      context: sheetContext,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除会话'),
        content: Text('确定删除「${conversation.displayTitle}」吗？删除后聊天记录不可见。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('chat_conversation_delete_confirm_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final error = await ref
        .read(chatControllerProvider(widget.member.id).notifier)
        .deleteConversation(conversation.id);
    if (error != null && mounted) {
      _showMessage(error);
    }
  }

  Future<void> _openHistory() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => Consumer(
        builder: (ctx, ref, _) {
          final state = ref.watch(chatControllerProvider(widget.member.id));
          final theme = Theme.of(ctx);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text('会话记录', style: theme.textTheme.titleMedium),
                  ),
                  if (state.conversations.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('还没有历史会话'),
                    )
                  else
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final conversation in state.conversations)
                            ListTile(
                              key: Key('chat_conversation_${conversation.id}'),
                              leading: Icon(
                                state.currentConversationId == conversation.id
                                    ? Icons.check_circle_outline
                                    : Icons.chat_bubble_outline,
                              ),
                              title: Text(
                                conversation.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                _formatTime(
                                  conversation.lastMessageAt ??
                                      conversation.updatedAt ??
                                      conversation.createdAt,
                                ),
                              ),
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                if (state.currentConversationId !=
                                    conversation.id) {
                                  unawaited(
                                    ref
                                        .read(
                                          chatControllerProvider(
                                            widget.member.id,
                                          ).notifier,
                                        )
                                        .selectConversation(conversation.id),
                                  );
                                }
                              },
                              trailing: IconButton(
                                key: Key(
                                  'chat_conversation_delete_${conversation.id}',
                                ),
                                tooltip: '删除会话',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => _confirmDeleteConversation(
                                  ctx,
                                  conversation,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _newConversation() async {
    final error = await ref
        .read(chatControllerProvider(widget.member.id).notifier)
        .newConversation();
    if (error != null && mounted) {
      _showMessage(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(chatControllerProvider(widget.member.id));

    final signature = state.messages.isEmpty
        ? ''
        : '${state.messages.length}:${state.messages.last.content.length}:${state.streaming}';
    if (signature != _lastSignature) {
      _lastSignature = signature;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(
            _scrollController.position.maxScrollExtent,
          );
        }
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 健康助手'),
        actions: [
          IconButton(
            key: const Key('chat_new_button'),
            tooltip: '新对话',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: _newConversation,
          ),
          IconButton(
            key: const Key('chat_history_button'),
            tooltip: '会话记录',
            icon: const Icon(Icons.history),
            onPressed: _openHistory,
          ),
        ],
      ),
      body: Column(
        children: [
          Material(
            key: const Key('chat_member_banner'),
            color: theme.colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.person_outline,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '当前成员：${widget.member.label}',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                        Text(
                          '回答会结合该成员的健康档案',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    key: const Key('chat_switch_member_button'),
                    onPressed: () => showMemberSwitcherSheet(context, ref),
                    child: const Text('切换'),
                  ),
                ],
              ),
            ),
          ),
          if (state.messages.any((message) => message.redFlagHit))
            _buildRedFlagBanner(theme),
          Expanded(child: _buildMessages(context, ref, state, theme)),
          if (_showQuickReplies(state)) _buildQuickReplies(theme, state),
          _buildInputArea(theme, state),
        ],
      ),
    );
  }

  Widget _buildRedFlagBanner(ThemeData theme) {
    return Material(
      key: const Key('chat_red_flag_banner'),
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: theme.colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '紧急提示：请立即拨打 120 或前往最近医院急诊。如有情绪危机，可拨打全国心理援助热线 12356。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _showQuickReplies(ChatState state) {
    if (state.streaming || state.messages.isEmpty) return false;
    final last = state.messages.last;
    return last.isAssistant && last.quickReplies.isNotEmpty;
  }

  Widget _buildQuickReplies(ThemeData theme, ChatState state) {
    final quickReplies = state.messages.last.quickReplies;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('您可以试试问：', style: theme.textTheme.labelLarge),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < quickReplies.length; i += 1)
                ActionChip(
                  key: Key('chat_quick_card_$i'),
                  label: Text(quickReplies[i]),
                  onPressed: state.streaming
                      ? null
                      : () => _sendQuickReply(quickReplies[i]),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMessages(
    BuildContext context,
    WidgetRef ref,
    ChatState state,
    ThemeData theme,
  ) {
    if (state.loading && !state.loaded) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(state.error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('chat_retry_button'),
                onPressed: () => ref
                    .read(
                      chatControllerProvider(widget.member.id).notifier,
                    )
                    .load(),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (state.messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.health_and_safety_outlined,
                size: 56,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 12),
              Text(
                '您好，我是健康纪 AI 健康助手',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                '可以问我健康问题，回答会结合当前成员的健康档案。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      key: const Key('chat_message_list'),
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      itemCount: state.messages.length,
      itemBuilder: (context, index) {
        final message = state.messages[index];
        final isStreaming = state.streaming &&
            index == state.messages.length - 1 &&
            message.isAssistant;
        int? busyProposalIndex;
        final busyKey = _proposalBusyKey;
        if (busyKey != null) {
          final separator = busyKey.lastIndexOf(':');
          if (separator > 0 && busyKey.substring(0, separator) == message.id) {
            busyProposalIndex = int.tryParse(
              busyKey.substring(separator + 1),
            );
          }
        }
        return _MessageBubble(
          message: message,
          isStreaming: isStreaming,
          busyProposalIndex: busyProposalIndex,
          onOpenQuickRecordCard: _openQuickRecordCard,
          onConfirmProposal: (proposalIndex) =>
              unawaited(_confirmProposal(message, proposalIndex)),
          onDismissProposal: (proposalIndex) =>
              unawaited(_dismissProposal(message, proposalIndex)),
        );
      },
    );
  }

  Widget _buildInputArea(ThemeData theme, ChatState state) {
    final canSend = !_sending &&
        !state.streaming &&
        _inputController.text.trim().isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(
                '以上内容由 AI 生成，仅供参考，不能替代医生的专业意见；如有不适请及时就医。',
                key: const Key('chat_disclaimer'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('chat_input_field'),
                      controller: _inputController,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 2000,
                      decoration: const InputDecoration(
                        hintText: '请输入健康问题…',
                        counterText: '',
                      ),
                      onChanged: (_) {
                        setState(() {});
                        unawaited(_saveDraft());
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    key: const Key('chat_send_button'),
                    tooltip: '发送',
                    onPressed: canSend ? _send : null,
                    icon: (_sending || state.streaming)
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.isStreaming,
    required this.onOpenQuickRecordCard,
    required this.onConfirmProposal,
    required this.onDismissProposal,
    this.busyProposalIndex,
  });

  final ChatMessage message;
  final bool isStreaming;
  final ValueChanged<QuickRecordCard> onOpenQuickRecordCard;
  final ValueChanged<int> onConfirmProposal;
  final ValueChanged<int> onDismissProposal;
  final int? busyProposalIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxWidth = MediaQuery.of(context).size.width * 0.82;

    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          key: ValueKey('chat_message_${message.id}'),
          constraints: BoxConstraints(maxWidth: maxWidth),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            message.content,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
        ),
      );
    }

    final content = message.content;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            key: ValueKey('chat_message_${message.id}'),
            constraints: BoxConstraints(maxWidth: maxWidth),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: content.isEmpty && isStreaming
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 8),
                      Text('正在生成回答…', style: theme.textTheme.bodyLarge),
                    ],
                  )
                : Text(
                    content.isEmpty ? '（无内容）' : content,
                    style: theme.textTheme.bodyLarge,
                  ),
          ),
          if (message.isAssistant)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Text(
                'AI 生成，仅供参考',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (message.quickRecordCards.isNotEmpty)
            for (var i = 0; i < message.quickRecordCards.length; i += 1)
              _QuickRecordCardTile(
                key: ValueKey(
                  'chat_quick_record_card_${message.id}_$i',
                ),
                card: message.quickRecordCards[i],
                enabled: !isStreaming,
                onTap: () => onOpenQuickRecordCard(message.quickRecordCards[i]),
              ),
          if (message.profileProposals.isNotEmpty)
            for (var i = 0; i < message.profileProposals.length; i += 1)
              _ProfileProposalTile(
                key: ValueKey('chat_profile_proposal_${message.id}_$i'),
                proposal: message.profileProposals[i],
                busy: busyProposalIndex == i,
                actionsEnabled: busyProposalIndex == null,
                onConfirm: () => onConfirmProposal(i),
                onDismiss: () => onDismissProposal(i),
              ),
        ],
      ),
    );
  }
}

class _QuickRecordCardTile extends StatelessWidget {
  const _QuickRecordCardTile({
    super.key,
    required this.card,
    required this.enabled,
    required this.onTap,
  });

  final QuickRecordCard card;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                Icon(
                  Icons.edit_note,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        card.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        card.summary,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                      if (card.note != null && card.note!.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            card.note!.trim(),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '去记录',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileProposalTile extends StatelessWidget {
  const _ProfileProposalTile({
    super.key,
    required this.proposal,
    required this.busy,
    required this.actionsEnabled,
    required this.onConfirm,
    required this.onDismiss,
  });

  final ProfileProposal proposal;
  final bool busy;
  final bool actionsEnabled;
  final VoidCallback onConfirm;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = proposal.detailSummary;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.assignment_ind_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '记入档案 · ${proposal.typeLabel}',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              detail.isEmpty ? proposal.name : '${proposal.name}（$detail）',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            if (proposal.isConfirmed)
              Row(
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Text('已记入健康档案', style: theme.textTheme.bodySmall),
                ],
              )
            else if (proposal.isDismissed)
              Text(
                '已忽略，不会记入档案',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              Row(
                children: [
                  FilledButton(
                    key: ValueKey('chat_proposal_confirm_${proposal.id}'),
                    onPressed: actionsEnabled && !busy ? onConfirm : null,
                    child: Text(busy ? '处理中…' : '记入档案'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: ValueKey('chat_proposal_dismiss_${proposal.id}'),
                    onPressed: actionsEnabled && !busy ? onDismiss : null,
                    child: const Text('暂不'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

String _formatTime(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  final parsed = DateTime.tryParse(raw)?.toLocal();
  if (parsed == null) return '';
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(parsed.month)}-${two(parsed.day)} ${two(parsed.hour)}:${two(parsed.minute)}';
}
