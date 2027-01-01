import { ServiceUnavailableException } from '@nestjs/common';
import type { ConfigService } from '@nestjs/config';
import {
  LlmUpstreamError,
  OpenAICompatibleProvider,
  parseExtraBody,
} from './openai-compatible.provider.js';
import type { LlmStreamChunk } from './llm-provider.interface.js';

function makeConfig(values: Record<string, string | undefined>): ConfigService {
  return {
    get: (key: string) => values[key],
  } as unknown as ConfigService;
}

const CONFIGURED = {
  LLM_BASE_URL: 'https://llm.example.com/v1/',
  LLM_API_KEY: 'test-key',
  LLM_MODEL: 'qwen-plus-test',
  LLM_TIMEOUT_MS: '5000',
};

function sseResponse(chunks: string[], status = 200): Response {
  const encoder = new TextEncoder();
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      for (const chunk of chunks) {
        controller.enqueue(encoder.encode(chunk));
      }
      controller.close();
    },
  });
  return new Response(stream, {
    status,
    headers: { 'Content-Type': 'text/event-stream' },
  });
}

async function collect(
  iterable: AsyncIterable<LlmStreamChunk>,
): Promise<LlmStreamChunk[]> {
  const events: LlmStreamChunk[] = [];
  for await (const chunk of iterable) events.push(chunk);
  return events;
}

describe('OpenAICompatibleProvider', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it('未配置 LLM_* 时 isConfigured=false，assertConfigured 抛 503 AI_NOT_CONFIGURED', async () => {
    const provider = new OpenAICompatibleProvider(
      makeConfig({ LLM_BASE_URL: '', LLM_API_KEY: '', LLM_MODEL: '' }),
    );

    expect(provider.isConfigured()).toBe(false);
    let caught: ServiceUnavailableException | undefined;
    try {
      provider.assertConfigured();
    } catch (error) {
      caught = error as ServiceUnavailableException;
    }
    expect(caught).toBeInstanceOf(ServiceUnavailableException);
    expect(caught?.getResponse()).toMatchObject({ code: 'AI_NOT_CONFIGURED' });

    const fetchMock = vi.fn();
    vi.stubGlobal('fetch', fetchMock);
    await expect(
      collect(
        provider.chatStream([{ role: 'user', content: 'hi' }]),
      ),
    ).rejects.toThrow(ServiceUnavailableException);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('流式解析 SSE delta 与 usage，并校验请求参数与鉴权头', async () => {
    const fetchMock = vi.fn(async () =>
      sseResponse([
        'data: {"model":"qwen-plus-2026-01-01","choices":[{"delta":{"content":"你"}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"好"}}]}\n\ndata: {"choices":[],"model":"qwen-plus-2026-01-01","usage":{"prompt_tokens":12,"completion_tokens":3}}\n\ndata: [DONE]\n\n',
      ]),
    );
    vi.stubGlobal('fetch', fetchMock);
    const provider = new OpenAICompatibleProvider(makeConfig(CONFIGURED));

    const events = await collect(
      provider.chatStream([
        { role: 'system', content: 'sys' },
        { role: 'user', content: 'hi' },
      ]),
    );

    expect(events).toEqual([
      { type: 'delta', content: '你' },
      { type: 'delta', content: '好' },
      {
        type: 'done',
        usage: {
          model: 'qwen-plus-2026-01-01',
          promptTokens: 12,
          completionTokens: 3,
        },
      },
    ]);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    const [url, init] = fetchMock.mock.calls[0] as unknown as [
      string,
      RequestInit,
    ];
    expect(url).toBe('https://llm.example.com/v1/chat/completions');
    expect(init.method).toBe('POST');
    const headers = init.headers as Record<string, string>;
    expect(headers.Authorization).toBe('Bearer test-key');
    const body = JSON.parse(init.body as string) as Record<string, unknown>;
    expect(body).toMatchObject({
      model: 'qwen-plus-test',
      stream: true,
      stream_options: { include_usage: true },
      temperature: 0.2,
      max_tokens: 800,
    });
    expect(body.messages).toEqual([
      { role: 'system', content: 'sys' },
      { role: 'user', content: 'hi' },
    ]);
  });

  it('支持 tools 请求字段与流式 tool_calls 增量拼接，在 done 前产出完整调用', async () => {
    const fetchMock = vi.fn(async () =>
      sseResponse([
        'data: {"choices":[{"delta":{"content":"好的"}}]}\n\n',
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","function":{"name":"show_quick","arguments":"{\\"record_"}}]}}]}\n\n',
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"type\\":4,\\"items\\":[]}"}}]}}]}\n\n',
        'data: {"choices":[{"delta":{"tool_calls":[{"index":1,"id":"call_2","function":{"name":"propose_item","arguments":"{}"}}]}}]}\n\n',
        'data: {"choices":[],"usage":{"prompt_tokens":20,"completion_tokens":8}}\n\ndata: [DONE]\n\n',
      ]),
    );
    vi.stubGlobal('fetch', fetchMock);
    const provider = new OpenAICompatibleProvider(makeConfig(CONFIGURED));
    const tools = [
      {
        type: 'function' as const,
        function: {
          name: 'show_quick',
          description: '快捷记录卡片',
          parameters: { type: 'object', properties: {} },
        },
      },
    ];

    const events = await collect(
      provider.chatStream([{ role: 'user', content: '血糖 6.1' }], {
        tools,
      }),
    );

    expect(events).toEqual([
      { type: 'delta', content: '好的' },
      {
        type: 'tool_call',
        call: {
          id: 'call_1',
          name: 'show_quick',
          arguments: '{"record_type":4,"items":[]}',
        },
      },
      {
        type: 'tool_call',
        call: { id: 'call_2', name: 'propose_item', arguments: '{}' },
      },
      {
        type: 'done',
        usage: {
          model: 'qwen-plus-test',
          promptTokens: 20,
          completionTokens: 8,
        },
      },
    ]);
    const body = JSON.parse(
      (fetchMock.mock.calls[0] as unknown as [string, RequestInit])[1]
        .body as string,
    ) as Record<string, unknown>;
    expect(body).toMatchObject({ tools, tool_choice: 'auto' });
  });

  it('未传 tools 时请求体不含 tools/tool_choice', async () => {
    const fetchMock = vi.fn(async () =>
      sseResponse([
        'data: {"choices":[{"delta":{"content":"ok"}}]}\n\n',
        'data: [DONE]\n\n',
      ]),
    );
    vi.stubGlobal('fetch', fetchMock);
    const provider = new OpenAICompatibleProvider(makeConfig(CONFIGURED));

    await collect(provider.chatStream([{ role: 'user', content: 'hi' }]));

    const body = JSON.parse(
      (fetchMock.mock.calls[0] as unknown as [string, RequestInit])[1]
        .body as string,
    ) as Record<string, unknown>;
    expect(body).not.toHaveProperty('tools');
    expect(body).not.toHaveProperty('tool_choice');
  });

  it('支持覆盖 temperature/maxTokens/model；无 usage 时估算 token', async () => {
    const fetchMock = vi.fn(async () =>
      sseResponse([
        'data: {"choices":[{"delta":{"content":"abc"}}]}\n\n',
        'data: [DONE]\n\n',
      ]),
    );
    vi.stubGlobal('fetch', fetchMock);
    const provider = new OpenAICompatibleProvider(makeConfig(CONFIGURED));

    const events = await collect(
      provider.chatStream([{ role: 'user', content: 'hello' }], {
        temperature: 0.5,
        maxTokens: 100,
        model: 'override-model',
      }),
    );

    const done = events.at(-1);
    expect(done?.type).toBe('done');
    if (done?.type === 'done') {
      expect(done.usage.model).toBe('override-model');
      expect(done.usage.promptTokens).toBeGreaterThan(0);
      expect(done.usage.completionTokens).toBeGreaterThan(0);
    }
    const body = JSON.parse(
      (fetchMock.mock.calls[0] as unknown as [string, RequestInit])[1]
        .body as string,
    ) as Record<string, unknown>;
    expect(body).toMatchObject({
      model: 'override-model',
      temperature: 0.5,
      max_tokens: 100,
    });
  });

  it('支持 options.timeoutMs 覆盖默认超时（意图识别 3 秒）', async () => {
    const fetchMock = vi.fn(async () =>
      sseResponse([
        'data: {"choices":[{"delta":{"content":"ok"}}]}\n\n',
        'data: [DONE]\n\n',
      ]),
    );
    vi.stubGlobal('fetch', fetchMock);
    const provider = new OpenAICompatibleProvider(makeConfig(CONFIGURED));
    const timeoutSpy = vi.spyOn(AbortSignal, 'timeout');
    try {
      await collect(
        provider.chatStream([{ role: 'user', content: 'hi' }], {
          timeoutMs: 3000,
        }),
      );
      expect(timeoutSpy).toHaveBeenCalledWith(3000);
    } finally {
      timeoutSpy.mockRestore();
    }
  });

  it('HTTP 非 2xx 抛 LlmUpstreamError（只暴露状态码）', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('sensitive body', { status: 401 })),
    );
    const provider = new OpenAICompatibleProvider(makeConfig(CONFIGURED));

    await expect(
      collect(provider.chatStream([{ role: 'user', content: 'hi' }])),
    ).rejects.toMatchObject({ name: 'LlmUpstreamError', reason: 'http_401' });
    await expect(
      collect(provider.chatStream([{ role: 'user', content: 'hi' }])),
    ).rejects.toBeInstanceOf(LlmUpstreamError);
  });

  it('网络异常抛 LlmUpstreamError(request_failed)', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => {
        throw new TypeError('socket closed');
      }),
    );
    const provider = new OpenAICompatibleProvider(makeConfig(CONFIGURED));

    await expect(
      collect(provider.chatStream([{ role: 'user', content: 'hi' }])),
    ).rejects.toMatchObject({ reason: 'request_failed' });
  });

  it('LLM_EXTRA_BODY 合并进请求体（如关闭思考），但核心字段不可被覆盖', async () => {
    const fetchMock = vi.fn(async () =>
      sseResponse([
        'data: {"choices":[{"delta":{"content":"ok"}}]}\n\n',
        'data: [DONE]\n\n',
      ]),
    );
    vi.stubGlobal('fetch', fetchMock);
    const provider = new OpenAICompatibleProvider(
      makeConfig({
        ...CONFIGURED,
        LLM_EXTRA_BODY:
          '{"reasoning_effort":"none","max_tokens":999999,"model":"hacked"}',
      }),
    );

    await collect(provider.chatStream([{ role: 'user', content: 'hi' }]));

    const body = JSON.parse(
      (fetchMock.mock.calls[0] as unknown as [string, RequestInit])[1]
        .body as string,
    ) as Record<string, unknown>;
    expect(body).toMatchObject({
      reasoning_effort: 'none',
      model: 'qwen-plus-test',
      max_tokens: 800,
      stream: true,
    });

    expect(parseExtraBody(undefined)).toEqual({});
    expect(parseExtraBody('not json')).toEqual({});
    expect(parseExtraBody('[1,2]')).toEqual({});
    expect(parseExtraBody('{"enable_thinking":false}')).toEqual({
      enable_thinking: false,
    });
  });
});
