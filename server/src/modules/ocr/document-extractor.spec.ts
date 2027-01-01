import {
  extractDocxText,
  extractPdfContent,
} from './document-extractor.js';
import { OcrRecognitionError } from './ocr-recognition.error.js';

/** 手工构造最小单页 PDF（可选含一段 ASCII 文本），供解析测试使用 */
function makePdf(text?: string): Buffer {
  const objects: string[] = [];
  objects.push('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');
  objects.push('2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n');
  objects.push(
    '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>\nendobj\n',
  );
  objects.push(
    '4 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n',
  );
  const stream = text
    ? `BT /F1 12 Tf 20 150 Td (${text}) Tj ET`
    : '';
  objects.push(
    `5 0 obj\n<< /Length ${stream.length} >>\nstream\n${stream}\nendstream\nendobj\n`,
  );
  let pdf = '%PDF-1.4\n';
  const offsets = [0];
  for (const obj of objects) {
    offsets.push(pdf.length);
    pdf += obj;
  }
  const xrefPos = pdf.length;
  pdf += `xref\n0 ${objects.length + 1}\n0000000000 65535 f \n`;
  for (let i = 1; i <= objects.length; i++) {
    pdf += `${String(offsets[i]).padStart(10, '0')} 00000 n \n`;
  }
  pdf += `trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n${xrefPos}\n%%EOF\n`;
  return Buffer.from(pdf, 'latin1');
}

describe('extractPdfContent', () => {
  it('有文字层的 PDF 提取文本，不渲染图片', () => {
    const result = extractPdfContent(
      makePdf('Hemoglobin HGB 100 g/L reference range 115-150 WBC 5.2'),
    );
    expect(result.text).toContain('Hemoglobin HGB 100 g/L');
    expect(result.images).toEqual([]);
  });

  it('无文字层的扫描版 PDF 渲染为 JPEG 页面图片', () => {
    const result = extractPdfContent(makePdf());
    expect(result.text).toBe('');
    expect(result.images).toHaveLength(1);
    expect(result.images[0]?.[0]).toBe(0xff);
    expect(result.images[0]?.[1]).toBe(0xd8);
  });

  it('损坏的 PDF 抛 OcrRecognitionError', () => {
    expect(() => extractPdfContent(Buffer.from('not a pdf'))).toThrow(
      OcrRecognitionError,
    );
  });
});

describe('extractDocxText', () => {
  it('损坏的 Word 文件抛 OcrRecognitionError', async () => {
    await expect(
      extractDocxText(Buffer.from('not a docx')),
    ).rejects.toBeInstanceOf(OcrRecognitionError);
  });
});
