import type { ConfigService } from '@nestjs/config';
import type {
  LlmChatOptions,
  LlmMessage,
  LlmProvider,
  LlmStreamChunk,
} from '../provider/llm-provider.interface.js';
import {
  INTENT_CODES,
  IntentClassifier,
  parseIntentLabel,
} from './intent-classifier.js';
import { PiiRedactor } from './pii-redactor.js';

const BANNED = /问诊|诊断|治疗|治愈|筛查|评估患病风险/;

interface HarnessOptions {
  configured?: boolean;
  output?: string;
  throwError?: boolean;
  providerModel?: string;
  intentModel?: string;
}

function makeHarness(options: HarnessOptions = {}) {
  const calls: Array<{ messages: LlmMessage[]; options?: LlmChatOptions }> = [];
  const provider: LlmProvider = {
    model: options.providerModel ?? 'main-model',
    isConfigured: () => options.configured ?? true,
    assertConfigured: vi.fn(),
    chatStream: (messages, chatOptions) => {
      calls.push({ messages, options: chatOptions });
      return (async function* (): AsyncGenerator<LlmStreamChunk> {
        if (options.throwError) throw new Error('timeout');
        yield {
          type: 'delta',
          content: options.output ?? '{"intent":"health"}',
        };
        yield {
          type: 'done',
          usage: {
            model: chatOptions?.model ?? 'main-model',
            promptTokens: 10,
            completionTokens: 5,
          },
        };
      })();
    },
  };
  const values: Record<string, string | undefined> = {
    LLM_INTENT_MODEL: options.intentModel,
  };
  const config = {
    get: (key: string) => values[key],
  } as unknown as ConfigService;
  const classifier = new IntentClassifier(provider, config, new PiiRedactor());
  return { classifier, calls };
}

describe('IntentClassifier', () => {
  it('解析 7 类意图标签与 TINYINT 代码，非法输出按 unsure', () => {
    expect(parseIntentLabel('{"intent":"health"}')).toEqual({
      intent: 'health',
      code: INTENT_CODES.health,
    });
    expect(parseIntentLabel('```json\n{"intent":"off_topic"}\n```')).toEqual({
      intent: 'off_topic',
      code: INTENT_CODES.off_topic,
    });
    expect(parseIntentLabel('{"intent":"report"}').code).toBe(2);
    expect(parseIntentLabel('{"intent":"medication"}').code).toBe(3);
    expect(parseIntentLabel('{"intent":"guidance"}').code).toBe(4);
    expect(parseIntentLabel('{"intent":"product"}').code).toBe(5);
    expect(parseIntentLabel('{"intent":"unsure"}').code).toBe(7);
    expect(parseIntentLabel('我不知道')).toEqual({
      intent: 'unsure',
      code: 7,
    });
    expect(parseIntentLabel('{"intent":"medical"}')).toEqual({
      intent: 'unsure',
      code: 7,
    });
  });

  it('使用 LLM_INTENT_MODEL、温度 0、max_tokens 512、3 秒超时，并带最近 2 轮对话', async () => {
    const h = makeHarness({
      intentModel: 'deepseek-flash-intent',
      output: '{"intent":"off_topic"}',
    });
    const result = await h.classifier.classify({
      content: '帮我写首诗 13800138000',
      history: [
        { role: 'user', content: '更早的问题' },
        { role: 'assistant', content: '更早的回答' },
        { role: 'user', content: '第一步 13900139000' },
        { role: 'assistant', content: '回复一' },
        { role: 'user', content: '第二步 13700137000' },
        { role: 'assistant', content: '回复二' },
      ],
    });

    expect(result).toEqual({ intent: 'off_topic', code: 6 });
    expect(h.calls).toHaveLength(1);
    const { messages, options } = h.calls[0];
    expect(options).toMatchObject({
      model: 'deepseek-flash-intent',
      temperature: 0,
      maxTokens: 512,
      timeoutMs: 3000,
    });
    expect(messages[0].role).toBe('system');
    expect(BANNED.test(messages[0].content)).toBe(false);
    // 只取最近 4 条历史（2 轮），用户消息脱敏，助手消息原样
    expect(messages).toHaveLength(6);
    expect(messages.slice(1, 5)).toEqual([
      { role: 'user', content: '第一步 [手机号已隐藏]' },
      { role: 'assistant', content: '回复一' },
      { role: 'user', content: '第二步 [手机号已隐藏]' },
      { role: 'assistant', content: '回复二' },
    ]);
    expect(messages[5]).toEqual({
      role: 'user',
      content: '帮我写首诗 [手机号已隐藏]',
    });
  });

  it('未配置 LLM_INTENT_MODEL 时回退主模型；未配置 provider 时不发请求并返回 unsure', async () => {
    const fallback = makeHarness();
    await fallback.classifier.classify({ content: '头疼' });
    expect(fallback.calls[0].options?.model).toBe('main-model');

    const unconfigured = makeHarness({ configured: false });
    const result = await unconfigured.classifier.classify({ content: '头疼' });
    expect(result).toEqual({ intent: 'unsure', code: 7 });
    expect(unconfigured.calls).toHaveLength(0);
  });

  it('分类模型超时/异常或输出无法解析时按 unsure（范围内）处理', async () => {
    const failing = makeHarness({ throwError: true });
    await expect(
      failing.classifier.classify({ content: '头疼' }),
    ).resolves.toEqual({ intent: 'unsure', code: 7 });

    const invalid = makeHarness({ output: '随便说点什么' });
    await expect(
      invalid.classifier.classify({ content: '头疼' }),
    ).resolves.toEqual({ intent: 'unsure', code: 7 });
  });
});
