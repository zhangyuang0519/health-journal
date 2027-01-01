import type { Conversation, Message } from '../../generated/prisma/client.js';
import {
  parseStoredMeta,
  type ProfileProposal,
  type QuickRecordCard,
} from '../ai/chat-tools.js';
import { loadTopicRepliesConfig } from '../ai/safety/safety-config.js';

export interface PublicConversation {
  id: string;
  memberId: string;
  title: string | null;
  lastMessageAt: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface PublicMessage {
  id: string;
  role: number;
  content: string;
  intent: number | null;
  isOffTopic: boolean;
  model: string | null;
  promptTokens: number | null;
  completionTokens: number | null;
  latencyMs: number | null;
  redFlagHit: boolean;
  /** 偏题固定话术（当日第 4 次起）附带的健康问题快捷卡片；仅这些助手消息返回 */
  quickReplies?: string[];
  /** 步骤 19：AI 回答附带的快捷记录卡片 */
  quickRecordCards?: QuickRecordCard[];
  /** 步骤 19：AI 提议“记入档案”的待确认项 */
  profileProposals?: ProfileProposal[];
  createdAt: string;
}

export function toPublicConversation(
  conversation: Conversation,
): PublicConversation {
  return {
    id: conversation.id.toString(),
    memberId: conversation.memberId.toString(),
    title: conversation.title,
    lastMessageAt: conversation.lastMessageAt
      ? conversation.lastMessageAt.toISOString()
      : null,
    createdAt: conversation.createdAt.toISOString(),
    updatedAt: conversation.updatedAt.toISOString(),
  };
}

export function toPublicMessage(message: Message): PublicMessage {
  const quickReplies = quickRepliesFor(message);
  const meta = parseStoredMeta(message.meta);
  return {
    id: message.id.toString(),
    role: message.role,
    content: message.content,
    intent: message.intent,
    isOffTopic: message.isOffTopic,
    model: message.model,
    promptTokens: message.promptTokens,
    completionTokens: message.completionTokens,
    latencyMs: message.latencyMs,
    redFlagHit: message.redFlagHit,
    createdAt: message.createdAt.toISOString(),
    ...(quickReplies ? { quickReplies } : {}),
    ...(meta.quickRecordCards
      ? { quickRecordCards: meta.quickRecordCards }
      : {}),
    ...(meta.profileProposals
      ? { profileProposals: meta.profileProposals }
      : {}),
  };
}

/**
 * 快捷卡片挂在第 3 次偏题及之后的助手消息上（第 3 条话术以“下面这些问题您可以试试”结尾，
 * 第 4 次起为固定话术）：实时 SSE 与历史消息接口共用同一映射，重进会话后仍能正确展示。
 */
function quickRepliesFor(message: Message): string[] | undefined {
  if (message.role !== 2 || !message.isOffTopic) return undefined;
  const config = loadTopicRepliesConfig();
  if (
    message.content !== config.replies[2] &&
    message.content !== config.fixedReply
  ) {
    return undefined;
  }
  return [...config.quickReplies];
}
