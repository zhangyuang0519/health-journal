import { Injectable, Logger } from '@nestjs/common';
import { PrismaService } from '../../prisma/prisma.service.js';
import { RedisService } from '../../redis/redis.service.js';
import type { IntentLabel } from './intent-classifier.js';
import {
  loadTopicRepliesConfig,
  type TopicRepliesConfig,
} from './safety-config.js';

export interface TopicGuardInput {
  userId: bigint;
  memberId: bigint;
  /** 偏题次数按会话独立计数（切换成员/新建会话重新获得三次机会） */
  conversationId: bigint;
  content: string;
  intent: IntentLabel;
}

export interface TopicGuardResult {
  blocked: boolean;
  /** 命中偏题时返回预置引导话术 */
  reply?: string;
  /** 偏题时展示的健康问题快捷卡片 */
  quickReplies?: string[];
  /** 当日偏题次数（Redis 异常时为 0，仅用于日志） */
  count?: number;
}

const SHANGHAI_OFFSET_MS = 8 * 60 * 60 * 1000;
const SHANGHAI_DATE = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'Asia/Shanghai',
});

/** 北京时间自然日 YYYY-MM-DD */
export function shanghaiDay(now = new Date()): string {
  return SHANGHAI_DATE.format(now);
}

/** 距离下一个北京时间零点还有多少秒（用于 Redis 当日过期） */
export function secondsUntilNextShanghaiMidnight(now = new Date()): number {
  const shifted = now.getTime() + SHANGHAI_OFFSET_MS;
  const shiftedDate = new Date(shifted);
  const nextMidnightShifted = Date.UTC(
    shiftedDate.getUTCFullYear(),
    shiftedDate.getUTCMonth(),
    shiftedDate.getUTCDate() + 1,
  );
  const nextMidnight = nextMidnightShifted - SHANGHAI_OFFSET_MS;
  return Math.max(1, Math.floor((nextMidnight - now.getTime()) / 1000));
}

/** 偏题当日计数 key：按账号 + 会员 + 会话隔离，切换成员/新建会话重新计数 */
export function offTopicCounterKey(
  userId: bigint,
  conversationId: bigint,
  now = new Date(),
): string {
  return `offtopic:${userId.toString()}:${conversationId.toString()}:${shanghaiDay(now)}`;
}

/**
 * 偏题计数与三次规则（流水线第 2 步）：
 * - off_topic 一律短路，不调用对话模型；
 * - 用 Redis `offtopic:{userId}:{yyyymmdd}` 按北京时间当日计数，当日过期；
 * - 第 1~3 次返回递进引导话术，第 4 次起返回固定话术；
 * - Redis 不可用时仍按偏题拦截（fail-closed），返回固定话术。
 */
@Injectable()
export class TopicGuard {
  private readonly logger = new Logger(TopicGuard.name);
  private readonly config: TopicRepliesConfig;

  constructor(
    private readonly redis: RedisService,
    private readonly prisma: PrismaService,
  ) {
    this.config = loadTopicRepliesConfig();
  }

  async check(input: TopicGuardInput): Promise<TopicGuardResult> {
    if (input.intent !== 'off_topic') {
      return { blocked: false };
    }

    const now = new Date();
    const key = offTopicCounterKey(input.userId, input.conversationId, now);
    let count: number;
    try {
      const ttl = secondsUntilNextShanghaiMidnight(now);
      const results = await this.redis.client
        .multi()
        .incr(key)
        .expire(key, ttl)
        .exec();
      const rawCount = results?.[0]?.[1];
      const parsed = Number(rawCount);
      if (!Number.isFinite(parsed) || parsed < 1) {
        throw new Error('REDIS_COUNTER_INVALID');
      }
      count = parsed;
    } catch {
      // fail-closed：即使计数失败也不放行偏题内容，不调用对话模型
      this.logger.warn('偏题计数失败，已按固定话术拦截（未调用对话模型）');
      return {
        blocked: true,
        reply: this.config.fixedReply,
        quickReplies: [...this.config.quickReplies],
        count: 0,
      };
    }

    const memberName = await this.resolveMemberName(input.memberId);
    const result: TopicGuardResult = {
      blocked: true,
      reply: this.replyFor(count, memberName),
      count,
    };
    // 第 1~2 次只给递进引导话术；第 3 次话术说“下面这些问题您可以试试”，从第 3 次起附带快捷卡片
    if (count >= 3) {
      result.quickReplies = [...this.config.quickReplies];
    }
    return result;
  }

  private replyFor(count: number, memberName: string): string {
    if (count <= 0 || count >= 4) return this.config.fixedReply;
    return this.config.replies[count - 1].replaceAll(
      '{memberName}',
      memberName,
    );
  }

  private async resolveMemberName(memberId: bigint): Promise<string> {
    try {
      const member = await this.prisma.member.findUnique({
        where: { id: memberId },
        select: { name: true },
      });
      const name = member?.name?.trim();
      return name && name.length > 0 ? name : '家人';
    } catch {
      return '家人';
    }
  }
}
