import type { Conversation, Message } from '../../generated/prisma/client.js';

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
  };
}
