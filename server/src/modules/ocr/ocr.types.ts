/** 识别任务支持的目标记录类型（1 体检报告 / 2 就诊记录） */
export const OCR_RECORD_TYPES = [1, 2] as const;

export const OCR_STATUS_PENDING = 0;
export const OCR_STATUS_PROCESSING = 1;
export const OCR_STATUS_SUCCESS = 2;
export const OCR_STATUS_FAILED = 3;

/** 置信度低于该阈值时确认页高亮提示核对 */
export const OCR_LOW_CONFIDENCE_THRESHOLD = 0.85;

export interface OcrRawItem {
  rawName?: string | null;
  name?: string | null;
  valueNum?: number | null;
  valueText?: string | null;
  unit?: string | null;
  refMin?: number | null;
  refMax?: number | null;
  refText?: string | null;
  confidence?: number | null;
}

/** 识别模型原始输出（16B 真实模型也应输出此结构；16A 为骨架假结果） */
export interface OcrRawResult {
  title?: string | null;
  occurredAt?: string | null;
  facility?: string | null;
  department?: string | null;
  doctor?: string | null;
  diagnosis?: string | null;
  notes?: string | null;
  extra?: Record<string, unknown> | null;
  fieldConfidence?: Record<string, number>;
  items?: OcrRawItem[];
}

export interface OcrResultItem {
  metricId: string | null;
  rawName: string | null;
  name: string;
  category: string | null;
  valueNum: number | null;
  valueText: string | null;
  unit: string | null;
  refMin: number | null;
  refMax: number | null;
  refText: string | null;
  flag: number | null;
  confidence: number;
}

/** Worker 标准化后的任务结果，确认页据此回填 */
export interface OcrTaskResult {
  recordType: number;
  title: string | null;
  occurredAt: string | null;
  facility: string | null;
  department: string | null;
  doctor: string | null;
  diagnosis: string | null;
  notes: string | null;
  extra: Record<string, unknown> | null;
  fieldConfidence: Record<string, number>;
  items: OcrResultItem[];
}
