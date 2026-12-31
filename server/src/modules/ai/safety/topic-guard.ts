import { Injectable } from '@nestjs/common';
import type { IntentLabel } from './intent-classifier.js';

export interface TopicGuardInput {
  userId: bigint;
  memberId: bigint;
  content: string;
  intent: IntentLabel;
}

export interface TopicGuardResult {
  blocked: boolean;
  /** 命中偏题时返回预置引导话术（步骤 12 接入） */
  reply?: string;
}

/**
 * 偏题计数与三次规则（流水线第 2 步）。
 * 步骤 11 最小版不拦截任何消息；步骤 12 接入 Redis 当日计数 + 预置话术，
 * off_topic 消息必须在此短路且不调用对话模型。
 */
@Injectable()
export class TopicGuard {
  async check(_input: TopicGuardInput): Promise<TopicGuardResult> {
    return { blocked: false };
  }
}
