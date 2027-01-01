import mammoth from 'mammoth';
import * as mupdf from 'mupdf';
import { OcrRecognitionError } from './ocr-recognition.error.js';

export const PDF_MIME = 'application/pdf';
export const DOCX_MIME =
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
export const DOC_MIME = 'application/msword';

const MIN_PDF_TEXT_CHARS = 30;
const MAX_PDF_RENDER_PAGES = 8;
const PDF_RENDER_SCALE = 1.5;
const PDF_JPEG_QUALITY = 75;

export interface PdfExtraction {
  /** 有文字层时提取出的文本；扫描版为空串 */
  text: string;
  /** 无文字层（扫描版）时渲染出的页面 JPEG 图片 */
  images: Buffer[];
}

/**
 * PDF 解析：
 * - 先尝试提取文字层；有效文字达到阈值 → 走文本结构化（便宜且准确）
 * - 文字层为空/过短（扫描版）→ 渲染前若干页为 JPEG，交给视觉模型
 */
export function extractPdfContent(buffer: Buffer): PdfExtraction {
  let doc: mupdf.Document;
  try {
    doc = mupdf.Document.openDocument(buffer, 'application/pdf');
  } catch {
    throw new OcrRecognitionError('PDF 文件无法打开，请确认文件未损坏后重试');
  }
  const pageCount = doc.countPages();
  if (pageCount <= 0) {
    throw new OcrRecognitionError('PDF 文件没有可识别的页面');
  }
  const textParts: string[] = [];
  for (let i = 0; i < pageCount; i++) {
    try {
      const page = doc.loadPage(i);
      textParts.push(page.toStructuredText({}).asText());
    } catch {
      // 个别页面无法提取文字时忽略，继续其它页
    }
  }
  const text = textParts.join('\n').replace(/\r/g, '').trim();
  if (text.replace(/\s+/g, '').length >= MIN_PDF_TEXT_CHARS) {
    return { text, images: [] };
  }
  const images: Buffer[] = [];
  const pageLimit = Math.min(pageCount, MAX_PDF_RENDER_PAGES);
  for (let i = 0; i < pageLimit; i++) {
    const page = doc.loadPage(i);
    const pixmap = page.toPixmap(
      mupdf.Matrix.scale(PDF_RENDER_SCALE, PDF_RENDER_SCALE),
      mupdf.ColorSpace.DeviceRGB,
      false,
      true,
    );
    try {
      images.push(Buffer.from(pixmap.asJPEG(PDF_JPEG_QUALITY)));
    } finally {
      pixmap.destroy();
    }
  }
  return { text: '', images };
}

/** Word（.docx）文字层提取；旧版 .doc 不支持 */
export async function extractDocxText(buffer: Buffer): Promise<string> {
  try {
    const result = await mammoth.extractRawText({ buffer });
    return (result.value ?? '').trim();
  } catch {
    throw new OcrRecognitionError('Word 文件无法解析，请确认文件未损坏后重试');
  }
}
