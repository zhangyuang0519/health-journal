import type { OcrRawResult } from './ocr.types.js';

/**
 * 16A 骨架阶段的假识别结果：用于跑通 上传 → 队列 → Worker → 确认页 → 保存 全链路。
 * 16B 接入真实多模态/文档识别模型后，由 OcrRecognizerService 改为真实结果。
 */
export function buildFakeOcrRawResult(recordType: number): OcrRawResult {
  if (recordType === 2) {
    return {
      title: '就诊记录（示例）',
      occurredAt: '2026-06-01',
      facility: '示例医院',
      department: '内科',
      doctor: '张医生',
      diagnosis: '上呼吸道感染，多休息多喝水',
      notes: '遵医嘱按时服药，不适随诊',
      extra: { prescription: '示例药物', fee: '128' },
      fieldConfidence: {
        title: 0.95,
        occurredAt: 0.94,
        facility: 0.93,
        department: 0.88,
        doctor: 0.66,
        diagnosis: 0.81,
        notes: 0.9,
        'extra.prescription': 0.72,
        'extra.fee': 0.91,
      },
      items: [],
    };
  }
  return {
    recordType: 1,
    title: '体检报告（示例）',
    occurredAt: '2026-06-01',
    facility: '示例医院',
    fieldConfidence: { title: 0.95, occurredAt: 0.94, facility: 0.92 },
    items: [
      {
        rawName: '血红蛋白',
        valueNum: 100,
        unit: 'g/L',
        confidence: 0.92,
      },
      {
        rawName: '白细胞',
        valueNum: 5.2,
        unit: '10^9/L',
        confidence: 0.62,
      },
      {
        rawName: '血小板',
        valueNum: 210,
        unit: '10^9/L',
        confidence: 0.88,
      },
    ],
  } as OcrRawResult;
}
