import { Injectable } from '@nestjs/common';
import { buildFakeOcrRawResult } from './ocr-fake-recognizer.js';
import type { OcrRawResult } from './ocr.types.js';

export interface OcrRecognizeInput {
  recordType: number;
  memberId: bigint;
  fileIds: string[];
}

/**
 * 识别器：16A 骨架阶段返回固定假结果（验证上传→队列→Worker→确认页链路）；
 * 16B 接入真实图片/PDF/Word 识别模型时替换 recognize 内部实现。
 */
@Injectable()
export class OcrRecognizerService {
  async recognize(input: OcrRecognizeInput): Promise<OcrRawResult> {
    return buildFakeOcrRawResult(input.recordType);
  }
}
