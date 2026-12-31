import { Injectable } from '@nestjs/common';

export type IntentLabel =
  | 'health'
  | 'report'
  | 'medication'
  | 'guidance'
  | 'product'
  | 'off_topic'
  | 'unsure';

/** 与 messages.intent 的 TINYINT 代码常量一致（设计文档 4.7） */
export const INTENT_CODES: Record<IntentLabel, number> = {
  health: 1,
  report: 2,
  medication: 3,
  guidance: 4,
  product: 5,
  off_topic: 6,
  unsure: 7,
};

export interface IntentResult {
  intent: IntentLabel;
  code: number;
}

/**
 * 意图识别（流水线第 1 步）。
 * 步骤 11（AI 问答最小版）暂按 in-scope 透传为 unsure；
 * 步骤 12 接入 qwen-flash JSON 输出分类器并落库真实意图。
 */
@Injectable()
export class IntentClassifier {
  async classify(_input: { content: string }): Promise<IntentResult> {
    return { intent: 'unsure', code: INTENT_CODES.unsure };
  }
}
