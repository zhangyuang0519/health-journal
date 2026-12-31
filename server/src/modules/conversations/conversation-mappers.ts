import type { Conversation, Message } from '../../generated/prisma/client.js';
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
  };
}

/**
 * 快捷卡片仅挂在第 4 次起的偏题固定话术上：实时 SSE 与历史消息接口共用同一映射，
 * 重进会话后第 4 次的快捷卡片仍然能展示，前 3 次不会提前出现。
 */
function quickRepliesFor(message: Message): string[] | undefined {
  if (message.role !== 2 || !message.isOffTopic) return undefined;
  const config = loadTopicRepliesConfig();
  if (message.content !== config.fixedReply) return undefined;
  return [...config.quickReplies];
}
