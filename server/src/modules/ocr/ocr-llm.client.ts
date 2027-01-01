import { Injectable, Logger } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { parseExtraBody } from '../ai/provider/openai-compatible.provider.js';
import { OcrRecognitionError } from './ocr-recognition.error.js';

export type OcrLlmContentPart =
  | { type: 'text'; text: string }
  | { type: 'image_url'; image_url: { url: string } };

export interface OcrLlmMessage {
  role: 'system' | 'user' | 'assistant';
  content: string | OcrLlmContentPart[];
}

interface OpenAiResponse {
  choices?: Array<{ message?: { content?: unknown } }>;
}

/**
 * 识别专用模型客户端（OpenAI 兼容，支持文本与图片 data URL）：
 * - 模型名读取 LLM_OCR_MODEL（缺省回退 LLM_MODEL），不写死
 * - 复用 LLM_BASE_URL / LLM_API_KEY / LLM_TIMEOUT_MS / LLM_EXTRA_BODY
 * - 日志不记录请求/响应正文（可能含健康数据）
 */
@Injectable()
export class OcrLlmClient {
  private readonly logger = new Logger(OcrLlmClient.name);
  private readonly baseUrl: string;
  private readonly apiKey: string;
  private readonly model: string;
  private readonly timeoutMs: number;
  private readonly extraBody: Record<string, unknown>;

  constructor(config: ConfigService) {
    this.baseUrl = (config.get<string>('LLM_BASE_URL') ?? '')
      .trim()
      .replace(/\/+$/, '');
    this.apiKey = (config.get<string>('LLM_API_KEY') ?? '').trim();
    this.model = (
      config.get<string>('LLM_OCR_MODEL') ??
      config.get<string>('LLM_MODEL') ??
      ''
    ).trim();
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

  /** 非流式调用，返回模型输出文本（预期为 JSON 字符串） */
  async completeJson(
    messages: OcrLlmMessage[],
    options?: { maxTokens?: number },
  ): Promise<string> {
    if (!this.isConfigured()) {
      throw new OcrRecognitionError('识别模型未配置，请联系管理员检查模型环境变量');
    }
    const body = {
      ...this.extraBody,
      model: this.model,
      messages,
      stream: false,
      temperature: 0,
      max_tokens: options?.maxTokens ?? 2000,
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
        signal: AbortSignal.timeout(this.timeoutMs),
      });
    } catch (error) {
      this.logger.warn(
        `OCR 模型请求失败 ${error instanceof Error ? error.name : 'UnknownError'}`,
      );
      throw new OcrRecognitionError('识别服务连接失败，请稍后重试');
    }
    if (!response.ok) {
      this.logger.warn(`OCR 模型返回非 2xx 状态 ${response.status}`);
      throw new OcrRecognitionError('识别服务暂时不可用，请稍后重试');
    }
    let payload: OpenAiResponse;
    try {
      payload = (await response.json()) as OpenAiResponse;
    } catch {
      throw new OcrRecognitionError('识别服务返回格式异常，请重试');
    }
    const content = payload.choices?.[0]?.message?.content;
    if (typeof content !== 'string' || content.trim().length === 0) {
      throw new OcrRecognitionError('识别服务未返回有效结果，请重试');
    }
    return content;
  }
}
