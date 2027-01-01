import type { PrismaService } from '../prisma/prisma.service.js';
import type { StorageService } from '../storage/storage.service.js';
import type { OcrLlmClient } from './ocr-llm.client.js';
import { OcrRecognitionError } from './ocr-recognition.error.js';
import { OcrRecognizerService } from './ocr-recognizer.service.js';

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
  const stream = text ? `BT /F1 12 Tf 20 150 Td (${text}) Tj ET` : '';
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

function makeService() {
  const prisma = { file: { findMany: vi.fn() } };
  const storage = { getObjectBuffer: vi.fn() };
  const llm = { completeJson: vi.fn() };
  const service = new OcrRecognizerService(
    prisma as unknown as PrismaService,
    storage as unknown as StorageService,
    llm as unknown as OcrLlmClient,
  );
  return { prisma, storage, llm, service };
}

const INPUT = { recordType: 1, memberId: 1n, fileIds: ['31'] };

describe('OcrRecognizerService', () => {
  it('图片文件：以 data URL 发给视觉模型并解析 JSON 输出', async () => {
    const { prisma, storage, llm, service } = makeService();
    prisma.file.findMany.mockResolvedValue([
      { id: 31n, ossKey: 'uploads/3/1/a.png', mime: 'image/png' },
    ]);
    storage.getObjectBuffer.mockResolvedValue(Buffer.from([1, 2, 3]));
    llm.completeJson.mockResolvedValue(
      JSON.stringify({
        title: '体检报告',
        items: [
          {
            name: '血红蛋白',
            value: 100,
            unit: 'g/L',
            refText: '115–150',
            confidence: 0.92,
          },
        ],
      }),
    );

    const raw = await service.recognize(INPUT);

    expect(prisma.file.findMany).toHaveBeenCalledWith({
      where: { id: { in: [31n] } },
      orderBy: { id: 'asc' },
    });
    expect(storage.getObjectBuffer).toHaveBeenCalledWith('uploads/3/1/a.png');
    const [messages, options] = llm.completeJson.mock.calls[0] as [
      Array<{ role: string; content: unknown }>,
      { maxTokens: number },
    ];
    expect(messages[0]?.role).toBe('system');
    expect(messages[1]?.role).toBe('user');
    const content = messages[1]?.content as Array<Record<string, unknown>>;
    expect(content[0]?.type).toBe('text');
    expect(content[0]?.text).toContain('体检报告/检查报告');
    expect(content[1]).toEqual({
      type: 'image_url',
      image_url: { url: 'data:image/png;base64,AQID' },
    });
    expect(options).toEqual({ maxTokens: 3000 });
    expect(raw.title).toBe('体检报告');
    expect(raw.items?.[0]).toMatchObject({
      name: '血红蛋白',
      valueNum: 100,
      confidence: 0.92,
    });
  });

  it('有文字层的 PDF：提取文本包裹后发送（纯文本消息）', async () => {
    const { prisma, storage, llm, service } = makeService();
    prisma.file.findMany.mockResolvedValue([
      { id: 32n, ossKey: 'uploads/3/1/report.pdf', mime: 'application/pdf' },
    ]);
    storage.getObjectBuffer.mockResolvedValue(
      makePdf('Hemoglobin HGB 100 g/L reference range 115-150 WBC 5.2'),
    );
    llm.completeJson.mockResolvedValue(
      JSON.stringify({ title: '体检报告', items: [] }),
    );

    const raw = await service.recognize({ ...INPUT, fileIds: ['32'] });

    const messages = llm.completeJson.mock.calls[0]?.[0] as Array<{
      content: unknown;
    }>;
    const content = messages[1]?.content;
    expect(typeof content).toBe('string');
    expect(content as string).toContain('<document_text>');
    expect(content as string).toContain('Hemoglobin HGB 100 g/L');
    expect(raw.items).toEqual([]);
  });

  it('扫描版 PDF：渲染页面图片走视觉模型', async () => {
    const { prisma, storage, llm, service } = makeService();
    prisma.file.findMany.mockResolvedValue([
      { id: 33n, ossKey: 'uploads/3/1/scan.pdf', mime: 'application/pdf' },
    ]);
    storage.getObjectBuffer.mockResolvedValue(makePdf());
    llm.completeJson.mockResolvedValue(JSON.stringify({ items: [] }));

    await service.recognize({ ...INPUT, fileIds: ['33'] });

    const messages = llm.completeJson.mock.calls[0]?.[0] as Array<{
      content: unknown;
    }>;
    const content = messages[1]?.content as Array<Record<string, unknown>>;
    expect(content[1]?.type).toBe('image_url');
    const imagePart = content[1] as { image_url: { url: string } } | undefined;
    expect(imagePart?.image_url.url.startsWith('data:image/jpeg;base64,')).toBe(
      true,
    );
  });

  it('旧版 .doc 明确提示另存，不读取文件', async () => {
    const { prisma, storage, service } = makeService();
    prisma.file.findMany.mockResolvedValue([
      { id: 34n, ossKey: 'uploads/3/1/old.doc', mime: 'application/msword' },
    ]);

    await expect(
      service.recognize({ ...INPUT, fileIds: ['34'] }),
    ).rejects.toMatchObject({
      userMessage: '暂不支持旧版 Word（.doc），请另存为 .docx 或 PDF 后重试',
    });
    expect(storage.getObjectBuffer).not.toHaveBeenCalled();
  });

  it('无文件/不支持类型/读取失败均抛 OcrRecognitionError', async () => {
    const { prisma, storage, service } = makeService();
    prisma.file.findMany.mockResolvedValue([]);
    await expect(service.recognize(INPUT)).rejects.toBeInstanceOf(
      OcrRecognitionError,
    );

    prisma.file.findMany.mockResolvedValue([
      { id: 35n, ossKey: 'uploads/3/1/a.txt', mime: 'text/plain' },
    ]);
    await expect(service.recognize(INPUT)).rejects.toMatchObject({
      userMessage: '不支持的文件类型，请上传图片、PDF 或 Word 文档',
    });

    prisma.file.findMany.mockResolvedValue([
      { id: 36n, ossKey: 'uploads/3/1/a.png', mime: 'image/png' },
    ]);
    storage.getObjectBuffer.mockRejectedValue(new Error('minio down'));
    await expect(service.recognize(INPUT)).rejects.toMatchObject({
      userMessage: '读取文件失败，请稍后重试',
    });
  });
});
