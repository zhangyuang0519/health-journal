import { Inject, Injectable } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import {
  LLM_PROVIDER,
  type LlmMessage,
  type LlmProvider,
} from '../provider/llm-provider.interface.js';
import { INTENT_PROMPT } from './intent-prompt.js';
import { PiiRedactor } from './pii-redactor.js';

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

export interface IntentHistoryMessage {
  role: 'user' | 'assistant';
  content: string;
}

export interface IntentInput {
  content: string;
  /** 最近 2 轮对话（按时间正序，最多 4 条） */
  history?: IntentHistoryMessage[];
}

export interface IntentResult {
  intent: IntentLabel;
  code: number;
}

const INTENT_LABELS = new Set<IntentLabel>([
  'health',
  'report',
  'medication',
  'guidance',
  'product',
  'off_topic',
  'unsure',
]);

/** 设计文档 4.5：意图识别温度 0、超时 3 秒；超时或出错按 unsure 处理 */
const INTENT_TIMEOUT_MS = 3000;
// deepseek-flash 等会先消耗少量思考 token，512 可避免长尾输入被 max_tokens 截断成空输出
const INTENT_MAX_TOKENS = 512;
const UNCERTAIN: IntentResult = {
  intent: 'unsure',
  code: INTENT_CODES.unsure,
};

/** 解析分类模型输出（只认 JSON 里的 intent，兼容代码块/多余文字） */
export function parseIntentLabel(raw: string): IntentResult {
  const match =
    raw.match(/"intent"\s*:\s*"([a-z_]+)"/i) ??
    raw.match(
      /\b(health|report|medication|guidance|product|off_topic|unsure)\b/i,
    );
  const label = match?.[1]?.toLowerCase() as IntentLabel | undefined;
  if (label && INTENT_LABELS.has(label)) {
    return { intent: label, code: INTENT_CODES[label] };
  }
  return { ...UNCERTAIN };
}

/**
 * 意图识别（流水线第 1 步）：输入最近 2 轮对话 + 当前消息，
 * 使用 LLM_INTENT_MODEL（缺省回退 LLM_MODEL）输出 JSON 意图标签。
 * 发送给模型前先做 PII 脱敏；任何超时/出错/解析失败均按 unsure（范围内）处理。
 */
@Injectable()
export class IntentClassifier {
  private readonly intentModel: string;

  constructor(
    @Inject(LLM_PROVIDER) private readonly provider: LlmProvider,
    config: ConfigService,
    private readonly piiRedactor: PiiRedactor,
  ) {
    const configured = (config.get<string>('LLM_INTENT_MODEL') ?? '').trim();
    this.intentModel = configured.length > 0 ? configured : provider.model;
  }

  async classify(input: IntentInput): Promise<IntentResult> {
    if (!this.provider.isConfigured()) {
      return { ...UNCERTAIN };
    }

    const messages: LlmMessage[] = [{ role: 'system', content: INTENT_PROMPT }];
    for (const item of (input.history ?? []).slice(-4)) {
      messages.push({
        role: item.role === 'user' ? 'user' : 'assistant',
        content:
          item.role === 'user'
            ? this.piiRedactor.redact(item.content)
            : item.content,
      });
    }
    messages.push({
      role: 'user',
      content: this.piiRedactor.redact(input.content),
    });

    try {
      let output = '';
      for await (const chunk of this.provider.chatStream(messages, {
        model: this.intentModel,
        temperature: 0,
        maxTokens: INTENT_MAX_TOKENS,
        timeoutMs: INTENT_TIMEOUT_MS,
      })) {
        if (chunk.type === 'delta') output += chunk.content;
      }
      return parseIntentLabel(output);
    } catch {
      // 超时 / 上游错误 / 未配置：不阻断问答，按 unsure 处理
      return { ...UNCERTAIN };
    }
  }
}
