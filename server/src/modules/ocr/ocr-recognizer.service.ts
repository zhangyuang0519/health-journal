import { Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';
import { StorageService } from '../storage/storage.service.js';
import {
  DOC_MIME,
  DOCX_MIME,
  PDF_MIME,
  extractDocxText,
  extractPdfContent,
} from './document-extractor.js';
import {
  OcrLlmClient,
  type OcrLlmContentPart,
} from './ocr-llm.client.js';
import {
  OCR_SYSTEM_PROMPT,
  buildOcrPrompt,
  parseOcrModelOutput,
} from './ocr-prompt.js';
import { OcrRecognitionError } from './ocr-recognition.error.js';
import type { OcrRawResult } from './ocr.types.js';

export interface OcrRecognizeInput {
  recordType: number;
  memberId: bigint;
  fileIds: string[];
}

interface ImagePayload {
  mime: string;
  base64: string;
}

/**
 * 真实识别实现：
 * - 图片（拍照/相册）：多模态模型直接识别
 * - PDF：有文字层 → 提取文本后交模型结构化；扫描版 → 渲染页面图片走多模态
 * - Word（.docx）：提取文本后交模型结构化；旧版 .doc 提示另存
 * 输出统一为 OcrRawResult，再经 normalizeOcrResult 标准化（词典匹配/参考范围/异常标记）
 */
@Injectable()
export class OcrRecognizerService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly storage: StorageService,
    private readonly llm: OcrLlmClient,
  ) {}

  async recognize(input: OcrRecognizeInput): Promise<OcrRawResult> {
    const fileIds = input.fileIds.map((id) => BigInt(id));
    const files =
      fileIds.length > 0
        ? await this.prisma.file.findMany({
            where: { id: { in: fileIds } },
            orderBy: { id: 'asc' },
          })
        : [];
    if (files.length === 0) {
      throw new OcrRecognitionError('未找到待识别的文件，请重新上传');
    }

    const images: ImagePayload[] = [];
    const textChunks: string[] = [];

    for (const file of files) {
      const mime = file.mime.toLowerCase();
      if (mime === DOC_MIME) {
        throw new OcrRecognitionError(
          '暂不支持旧版 Word（.doc），请另存为 .docx 或 PDF 后重试',
        );
      }
      const isImage = mime.startsWith('image/');
      const isPdf = mime === PDF_MIME;
      const isDocx = mime === DOCX_MIME;
      if (!isImage && !isPdf && !isDocx) {
        throw new OcrRecognitionError(
          '不支持的文件类型，请上传图片、PDF 或 Word 文档',
        );
      }
      let buffer: Buffer;
      try {
        buffer = await this.storage.getObjectBuffer(file.ossKey);
      } catch {
        throw new OcrRecognitionError('读取文件失败，请稍后重试');
      }
      if (isImage) {
        images.push({
          mime: mime === 'image/jpg' ? 'image/jpeg' : mime,
          base64: buffer.toString('base64'),
        });
      } else if (isPdf) {
        const extracted = extractPdfContent(buffer);
        if (extracted.images.length > 0) {
          for (const image of extracted.images) {
            images.push({ mime: 'image/jpeg', base64: image.toString('base64') });
          }
        } else if (extracted.text.length > 0) {
          textChunks.push(extracted.text);
        }
      } else {
        const text = await extractDocxText(buffer);
        if (text.length === 0) {
          throw new OcrRecognitionError(
            '未能从 Word 文件中提取到文字，请确认文件内容或改传 PDF',
          );
        }
        textChunks.push(text);
      }
    }

    if (images.length === 0 && textChunks.length === 0) {
      throw new OcrRecognitionError(
        '未能从文件中提取到可识别内容，请确认文件内容后重试',
      );
    }

    const prompt = buildOcrPrompt(input.recordType, {
      text: textChunks.join('\n\n'),
      imageCount: images.length,
    });
    const userContent: string | OcrLlmContentPart[] =
      images.length > 0
        ? [
            { type: 'text', text: prompt },
            ...images.map(
              (image): OcrLlmContentPart => ({
                type: 'image_url',
                image_url: { url: `data:${image.mime};base64,${image.base64}` },
              }),
            ),
          ]
        : prompt;

    const content = await this.llm.completeJson(
      [
        { role: 'system', content: OCR_SYSTEM_PROMPT },
        { role: 'user', content: userContent },
      ],
      { maxTokens: 3000 },
    );
    return parseOcrModelOutput(content);
  }
}
