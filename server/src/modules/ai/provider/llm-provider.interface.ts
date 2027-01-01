export const LLM_PROVIDER = 'LLM_PROVIDER';

export type LlmRole = 'system' | 'user' | 'assistant';

export interface LlmMessage {
  role: LlmRole;
  content: string;
}

export interface LlmToolFunctionDefinition {
  name: string;
  description?: string;
  parameters: Record<string, unknown>;
}

export interface LlmToolDefinition {
  type: 'function';
  function: LlmToolFunctionDefinition;
}

export interface LlmToolCall {
  id: string;
  name: string;
  /** 模型返回的原始 JSON 参数字符串，由调用方解析与校验 */
  arguments: string;
}

export interface LlmChatOptions {
  temperature?: number;
  maxTokens?: number;
  model?: string;
  /** 单次请求超时（毫秒）；缺省使用 LLM_TIMEOUT_MS */
  timeoutMs?: number;
  tools?: LlmToolDefinition[];
  toolChoice?: 'auto' | 'none';
}

export interface LlmUsage {
  model: string;
  promptTokens: number;
  completionTokens: number;
}

export type LlmStreamChunk =
  | { type: 'delta'; content: string }
  | { type: 'tool_call'; call: LlmToolCall }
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
