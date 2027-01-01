import {
  Inject,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import { Prisma } from '../../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import {
  toPublicConversation,
  toPublicMessage,
  type PublicConversation,
  type PublicMessage,
} from '../conversations/conversation-mappers.js';
import {
  CHAT_TOOL_DEFINITIONS,
  parseChatToolCalls,
  type MessageMeta,
} from './chat-tools.js';
import { ContextBuilder } from './context-builder.js';
import { PromptTemplates } from './prompt-templates.js';
import {
  LLM_PROVIDER,
  type LlmMessage,
  type LlmProvider,
  type LlmToolCall,
  type LlmUsage,
} from './provider/llm-provider.interface.js';
import { IntentClassifier } from './safety/intent-classifier.js';
import { OutputGuard } from './safety/output-guard.js';
import { PiiRedactor } from './safety/pii-redactor.js';
import { RedFlagDetector } from './safety/red-flag.detector.js';
import { TopicGuard } from './safety/topic-guard.js';

export interface ChatStreamInput {
  userId: bigint;
  conversation: { id: bigint; memberId: bigint };
  content: string;
}

export type ChatStreamEvent =
  | { type: 'delta'; content: string }
  | {
      type: 'done';
      userMessage: PublicMessage;
      assistantMessage: PublicMessage;
      conversation: PublicConversation;
    };

interface SaveExchangeInput {
  conversationId: bigint;
  memberId: bigint;
  userContent: string;
  assistantContent: string;
  intent: number;
  isOffTopic: boolean;
  redFlagHit: boolean;
  model: string | null;
  promptTokens: number | null;
  completionTokens: number | null;
  latencyMs: number | null;
  meta?: MessageMeta | null;
}

const MAX_CONTEXT_HISTORY = 20; // 最近 10 轮（用户 + 助手各 10 条）

/** 用户输入进入模型提示词前用分隔符包裹（AGENTS §6，防注入） */
export function wrapUserData(content: string): string {
  const safe = content.replace(/<\/user_input>/gi, '＜/user_input＞');
  return `<user_input>\n${safe}\n</user_input>`;
}

/**
 * AI 问答编排（步骤 12 安全流水线）。
 * 流水线顺序固定（AGENTS.md §6）：
 * 意图识别 → 偏题计数 → 红旗检测 → PII 脱敏 → 上下文构建 → 模型调用 → 输出过滤 → 落库
 * 日志只记录意图/模型/token/延迟/是否命中红旗，不记录用户内容与健康数据。
 */
@Injectable()
export class ChatService {
  private readonly logger = new Logger(ChatService.name);

  constructor(
    @Inject(LLM_PROVIDER) private readonly provider: LlmProvider,
    private readonly contextBuilder: ContextBuilder,
    private readonly promptTemplates: PromptTemplates,
    private readonly piiRedactor: PiiRedactor,
    private readonly intentClassifier: IntentClassifier,
    private readonly topicGuard: TopicGuard,
    private readonly redFlagDetector: RedFlagDetector,
    private readonly outputGuard: OutputGuard,
    private readonly prisma: PrismaService,
  ) {}

  assertAvailable(): void {
    this.provider.assertConfigured();
  }

  async *streamReply(input: ChatStreamInput): AsyncGenerator<ChatStreamEvent> {
    // 1. 意图识别：最近 2 轮对话 + 当前消息（分类器内部做 PII 脱敏）
    const intentHistoryRows = await this.recentMessages(
      input.conversation.id,
      4,
    );
    const intentHistory = intentHistoryRows
      .filter((message) => message.role === 1 || message.role === 2)
      .map((message) => ({
        role: message.role === 1 ? ('user' as const) : ('assistant' as const),
        content: message.content,
      }));
    const intent = await this.intentClassifier.classify({
      content: input.content,
      history: intentHistory,
    });

    // 2. 偏题计数 / 三次规则：命中后短路，不调用对话模型
    const topic = await this.topicGuard.check({
      userId: input.userId,
      memberId: input.conversation.memberId,
      conversationId: input.conversation.id,
      content: input.content,
      intent: intent.intent,
    });
    if (topic.blocked) {
      const reply =
        topic.reply ??
        '这个问题超出了我的能力范围。我是健康助手，可以帮您解答健康问题。';
      this.logger.log(
        `偏题拦截（未调用对话模型） intent=${intent.intent} count=${topic.count ?? 0}`,
      );
      const saved = await this.saveExchange({
        conversationId: input.conversation.id,
        memberId: input.conversation.memberId,
        userContent: input.content,
        assistantContent: reply,
        intent: intent.code,
        isOffTopic: true,
        redFlagHit: false,
        model: null,
        promptTokens: null,
        completionTokens: null,
        latencyMs: 0,
      });
      yield { type: 'done', ...saved };
      return;
    }

    // 3. 红旗检测（配置词表，命中后强化 system prompt）
    const redFlag = this.redFlagDetector.detect(input.content);
    const redFlagHit = redFlag.hit;

    // 4. PII 脱敏（用户输入与历史用户消息）
    const redactedContent = this.piiRedactor.redact(input.content);

    // 5. 上下文构建：成员档案摘要（Redis 缓存）+ 最近 10 轮对话
    const memberContext = await this.contextBuilder.build(
      input.conversation.memberId,
    );
    const systemPrompt = this.promptTemplates.buildSystemPrompt(
      memberContext,
      { redFlagType: redFlag.type },
    );
    const recent = await this.recentMessages(
      input.conversation.id,
      MAX_CONTEXT_HISTORY,
    );
    const messages: LlmMessage[] = [
      { role: 'system', content: systemPrompt },
    ];
    for (const message of recent) {
      if (message.role === 1) {
        messages.push({
          role: 'user',
          content: wrapUserData(this.piiRedactor.redact(message.content)),
        });
      } else if (message.role === 2) {
        messages.push({ role: 'assistant', content: message.content });
      }
    }
    messages.push({
      role: 'user',
      content: wrapUserData(redactedContent),
    });

    // 6. 模型调用（SSE 流式）+ 7. 输出过滤（按句缓冲过滤后下发，落库与展示一致）
    const startedAt = Date.now();
    const outputStream = this.outputGuard.createStreamFilter();
    let fullContent = '';
    let usage: LlmUsage = {
      model: this.provider.model,
      promptTokens: 0,
      completionTokens: 0,
    };
    const toolCalls: LlmToolCall[] = [];
    for await (const chunk of this.provider.chatStream(messages, {
      temperature: 0.2,
      maxTokens: 800,
      tools: CHAT_TOOL_DEFINITIONS,
      toolChoice: 'auto',
    })) {
      if (chunk.type === 'delta') {
        const safeChunk = outputStream.push(chunk.content);
        if (safeChunk.length > 0) {
          fullContent += safeChunk;
          yield { type: 'delta', content: safeChunk };
        }
      } else if (chunk.type === 'tool_call') {
        toolCalls.push(chunk.call);
      } else {
        usage = chunk.usage;
      }
    }
    const tail = outputStream.flush();
    if (tail.length > 0) {
      fullContent += tail;
      yield { type: 'delta', content: tail };
    }

    // 结构化卡片与档案提议：参数经服务端校验与去重，输出过滤不影响工具参数
    const cards = parseChatToolCalls(toolCalls, memberContext.profileItems ?? []);
    const meta: MessageMeta = {};
    if (cards.quickRecordCards.length > 0) {
      meta.quickRecordCards = cards.quickRecordCards;
    }
    if (cards.profileProposals.length > 0) {
      meta.profileProposals = cards.profileProposals;
    }
    const hasMeta =
      meta.quickRecordCards !== undefined ||
      meta.profileProposals !== undefined;

    if (fullContent.trim().length === 0) {
      if (hasMeta) {
        // 模型只返回了工具调用时的安全兜底文案
        const fallback =
          meta.quickRecordCards && meta.profileProposals
            ? '已为你生成快捷记录卡片和档案提议，确认后才会写入档案。'
            : meta.quickRecordCards
              ? '已为你生成快捷记录卡片，点击卡片即可预填记录。'
              : '已为你生成档案提议，确认后才会记入档案。';
        fullContent = fallback;
        yield { type: 'delta', content: fallback };
      } else {
        throw new Error('LLM_EMPTY_RESPONSE');
      }
    }
    const latencyMs = Math.max(0, Date.now() - startedAt);

    // 8. 落库（用户消息 + 助手消息 + 会话更新）
    const saved = await this.saveExchange({
      conversationId: input.conversation.id,
      memberId: input.conversation.memberId,
      userContent: input.content,
      assistantContent: fullContent,
      intent: intent.code,
      isOffTopic: false,
      redFlagHit,
      model: usage.model,
      promptTokens: usage.promptTokens,
      completionTokens: usage.completionTokens,
      latencyMs,
      meta: hasMeta ? meta : null,
    });
    this.logger.log(
      `AI 问答完成 intent=${intent.intent} model=${usage.model} redFlagHit=${redFlagHit} promptTokens=${usage.promptTokens} completionTokens=${usage.completionTokens} latencyMs=${latencyMs}`,
    );
    yield { type: 'done', ...saved };
  }

  /** 取最近 N 条消息（按时间正序返回，用于上下文） */
  private async recentMessages(conversationId: bigint, limit: number) {
    const rows = await this.prisma.message.findMany({
      where: { conversationId },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
      take: limit,
    });
    return rows.reverse();
  }

  private async saveExchange(input: SaveExchangeInput): Promise<{
    userMessage: PublicMessage;
    assistantMessage: PublicMessage;
    conversation: PublicConversation;
  }> {
    return this.prisma.$transaction(async (tx) => {
      const existing = await tx.conversation.findUnique({
        where: { id: input.conversationId },
      });
      if (!existing || existing.deletedAt) {
        throw new NotFoundException({
          code: 'CONVERSATION_NOT_FOUND',
          message: '会话不存在',
        });
      }

      const userMessage = await tx.message.create({
        data: {
          conversationId: input.conversationId,
          role: 1,
          content: input.userContent,
          intent: input.intent,
          isOffTopic: input.isOffTopic,
          redFlagHit: input.redFlagHit,
        },
      });
      const assistantMessage = await tx.message.create({
        data: {
          conversationId: input.conversationId,
          role: 2,
          content: input.assistantContent,
          intent: input.intent,
          isOffTopic: input.isOffTopic,
          model: input.model,
          promptTokens: input.promptTokens,
          completionTokens: input.completionTokens,
          latencyMs: input.latencyMs,
          redFlagHit: input.redFlagHit,
          ...(input.meta
            ? { meta: input.meta as unknown as Prisma.InputJsonValue }
            : {}),
        },
      });
      const title =
        existing.title && existing.title.trim().length > 0
          ? existing.title
          : previewTitle(input.userContent);
      const conversation = await tx.conversation.update({
        where: { id: input.conversationId },
        data: {
          title,
          lastMessageAt: assistantMessage.createdAt,
        },
      });
      return {
        userMessage: toPublicMessage(userMessage),
        assistantMessage: toPublicMessage(assistantMessage),
        conversation: toPublicConversation(conversation),
      };
    });
  }
}

function previewTitle(content: string): string {
  const normalized = content.replace(/\s+/g, ' ').trim();
  if (normalized.length === 0) return '新对话';
  return normalized.slice(0, 30);
}
