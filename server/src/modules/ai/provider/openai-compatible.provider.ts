import { Injectable, ServiceUnavailableException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import type {
  LlmChatOptions,
  LlmMessage,
  LlmProvider,
  LlmStreamChunk,
  LlmUsage,
} from './llm-provider.interface.js';

export class LlmUpstreamError extends Error {
  constructor(readonly reason: string) {
    super(reason);
    this.name = 'LlmUpstreamError';
  }
}

interface OpenAiToolCallDelta {
  index?: unknown;
  id?: unknown;
  function?: { name?: unknown; arguments?: unknown };
}

interface OpenAiStreamChunk {
  model?: unknown;
  choices?: Array<{
    delta?: { content?: unknown; tool_calls?: unknown };
  }>;
  usage?: {
    prompt_tokens?: unknown;
    completion_tokens?: unknown;
  };
}

/**
 * 可选请求附加字段（JSON 对象字符串），用于厂商特有开关，
 * 如 DeepSeek 关闭思考：{"reasoning_effort":"none"}；通义关闭思考：{"enable_thinking":false}。
 * 解析失败或不是对象时视为未配置，不影响服务启动。
 */
export function parseExtraBody(
  raw: string | undefined,
): Record<string, unknown> {
  if (!raw || raw.trim().length === 0) return {};
  try {
    const parsed: unknown = JSON.parse(raw);
    if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
      return parsed as Record<string, unknown>;
    }
  } catch {
    // 忽略格式错误，按未配置处理
  }
  return {};
}

/**
 * OpenAI 兼容接口 Provider（设计文档 4.2.2 / 4.5）：
 * - 配置全部来自环境变量：LLM_BASE_URL / LLM_API_KEY / LLM_MODEL / LLM_EXTRA_BODY
 * - 不写死模型名；不记录请求/响应正文（可能含健康数据）
 * - stream=true 解析 SSE，收集 usage 后产出 done
 */
@Injectable()
export class OpenAICompatibleProvider implements LlmProvider {
  private readonly baseUrl: string;
  private readonly apiKey: string;
  readonly model: string;
  private readonly timeoutMs: number;
  private readonly extraBody: Record<string, unknown>;

  constructor(config: ConfigService) {
    this.baseUrl = (config.get<string>('LLM_BASE_URL') ?? '')
      .trim()
      .replace(/\/+$/, '');
    this.apiKey = (config.get<string>('LLM_API_KEY') ?? '').trim();
    this.model = (config.get<string>('LLM_MODEL') ?? '').trim();
    const timeout = Number(config.get<string>('LLM_TIMEOUT_MS') ?? 60000);
    this.timeoutMs = Number.isFinite(timeout) && timeout > 0 ? timeout : 60000;
    this.extraBody = parseExtraBody(config.get<string>('LLM_EXTRA_BODY'));
  }

  isConfigured(): boolean {
    return (
      this.baseUrl.length > 0 &&
      this.apiKey.length > 0 &&
      this.model.length > 0
    );
  }

  assertConfigured(): void {
    if (!this.isConfigured()) {
      throw new ServiceUnavailableException({
        code: 'AI_NOT_CONFIGURED',
        message: 'AI 服务未配置，请检查模型环境变量',
      });
    }
  }

  async *chatStream(
    messages: LlmMessage[],
    options?: LlmChatOptions,
  ): AsyncIterable<LlmStreamChunk> {
    this.assertConfigured();

    const model = options?.model ?? this.model;
    const timeoutMs =
      typeof options?.timeoutMs === 'number' &&
      Number.isFinite(options.timeoutMs) &&
      options.timeoutMs > 0
        ? options.timeoutMs
        : this.timeoutMs;
    const body = {
      ...this.extraBody,
      model,
      messages,
      stream: true,
      stream_options: { include_usage: true },
      temperature: options?.temperature ?? 0.2,
      max_tokens: options?.maxTokens ?? 800,
      ...(options?.tools && options.tools.length > 0
        ? { tools: options.tools, tool_choice: options.toolChoice ?? 'auto' }
        : {}),
    };

    let response: Response;
    try {
      response = await fetch(`${this.baseUrl}/chat/completions`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${this.apiKey}`,
        },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch {
      throw new LlmUpstreamError('request_failed');
    }

    if (!response.ok || !response.body) {
      // 只暴露 HTTP 状态码，不打印响应正文/请求内容
      throw new LlmUpstreamError(`http_${response.status}`);
    }

    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    let buffer = '';
    let streamModel = model;
    let usage: LlmUsage | null = null;
    let output = '';
    let finished = false;
    const toolCalls = new Map<
      number,
      { id: string; name: string; arguments: string }
    >();

    try {
      while (!finished) {
        const { done, value } = await reader.read();
        if (done) break;
        buffer += decoder.decode(value, { stream: true });

        let newlineIndex = buffer.indexOf('\n');
        while (newlineIndex >= 0) {
          const line = buffer.slice(0, newlineIndex).trim();
          buffer = buffer.slice(newlineIndex + 1);
          newlineIndex = buffer.indexOf('\n');

          if (!line || line.startsWith(':')) continue;
          if (!line.startsWith('data:')) continue;
          const data = line.slice(5).trim();
          if (data === '[DONE]') {
            finished = true;
            break;
          }

          let parsed: OpenAiStreamChunk;
          try {
            parsed = JSON.parse(data) as OpenAiStreamChunk;
          } catch {
            continue;
          }

          if (typeof parsed.model === 'string' && parsed.model.length > 0) {
            streamModel = parsed.model;
          }

          const content = parsed.choices?.[0]?.delta?.content;
          if (typeof content === 'string' && content.length > 0) {
            output += content;
            yield { type: 'delta', content };
          }

          const rawToolCalls = parsed.choices?.[0]?.delta?.tool_calls;
          if (Array.isArray(rawToolCalls)) {
            for (const rawCall of rawToolCalls as OpenAiToolCallDelta[]) {
              const index =
                typeof rawCall.index === 'number' ? rawCall.index : 0;
              const current = toolCalls.get(index) ?? {
                id: '',
                name: '',
                arguments: '',
              };
              if (typeof rawCall.id === 'string' && rawCall.id.length > 0) {
                current.id = rawCall.id;
              }
              if (
                typeof rawCall.function?.name === 'string' &&
                rawCall.function.name.length > 0
              ) {
                current.name += rawCall.function.name;
              }
              if (typeof rawCall.function?.arguments === 'string') {
                current.arguments += rawCall.function.arguments;
              }
              toolCalls.set(index, current);
            }
          }

          if (parsed.usage) {
            const promptTokens = Number(parsed.usage.prompt_tokens);
            const completionTokens = Number(parsed.usage.completion_tokens);
            if (
              Number.isFinite(promptTokens) &&
              Number.isFinite(completionTokens)
            ) {
              usage = {
                model: streamModel,
                promptTokens,
                completionTokens,
              };
            }
          }
        }
      }
    } catch {
      throw new LlmUpstreamError('stream_failed');
    } finally {
      reader.releaseLock();
    }

    for (const [, call] of [...toolCalls.entries()].sort(
      (a, b) => a[0] - b[0],
    )) {
      if (call.name.trim().length === 0) continue;
      yield {
        type: 'tool_call',
        call: {
          id: call.id || `call_${call.name}`,
          name: call.name,
          arguments: call.arguments,
        },
      };
    }

    yield {
      type: 'done',
      usage:
        usage ?? {
          model: streamModel,
          promptTokens: estimateTokens(
            messages.map((m) => m.content).join('\n'),
          ),
          completionTokens: estimateTokens(output),
        },
    };
  }
}

/** 个别兼容厂商不返回 usage 时的保守估算（约 2 字符/token） */
export function estimateTokens(text: string): number {
  if (text.length === 0) return 0;
  return Math.max(1, Math.ceil(text.length / 2));
}
