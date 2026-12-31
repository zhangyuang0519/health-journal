export const LLM_PROVIDER = 'LLM_PROVIDER';

export type LlmRole = 'system' | 'user' | 'assistant';

export interface LlmMessage {
  role: LlmRole;
  content: string;
}

export interface LlmChatOptions {
  temperature?: number;
  maxTokens?: number;
  model?: string;
  /** 单次请求超时（毫秒）；缺省使用 LLM_TIMEOUT_MS */
  timeoutMs?: number;
}

export interface LlmUsage {
  model: string;
  promptTokens: number;
  completionTokens: number;
}

export type LlmStreamChunk =
  | { type: 'delta'; content: string }
  | { type: 'done'; usage: LlmUsage };

export interface LlmProvider {
  /** 当前配置的对话模型名（来自环境变量 LLM_MODEL） */
  readonly model: string;

  isConfigured(): boolean;

  assertConfigured(): void;

  chatStream(
    messages: LlmMessage[],
    options?: LlmChatOptions,
  ): AsyncIterable<LlmStreamChunk>;
}
