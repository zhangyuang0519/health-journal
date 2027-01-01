import { parseDateOnly } from '../members/member-date.js';
import type { PrismaService } from '../prisma/prisma.service.js';
import { buildFakeOcrRawResult } from './ocr-fake-recognizer.js';
import type { OcrQueueService } from './ocr-queue.service.js';
import { OcrRecognitionError } from './ocr-recognition.error.js';
import type { OcrRecognizerService } from './ocr-recognizer.service.js';
import { OcrService } from './ocr.service.js';
import {
  OCR_STATUS_FAILED,
  OCR_STATUS_PENDING,
  OCR_STATUS_PROCESSING,
  OCR_STATUS_SUCCESS,
  type OcrTaskResult,
} from './ocr.types.js';

const NOW = new Date('2026-06-01T00:00:00.000Z');
const BIRTH = parseDateOnly('1985-01-01');

const METRICS = [
  {
    id: 1n,
    code: 'HGB',
    name: '血红蛋白',
    aliases: ['血红蛋白', 'HGB'],
    category: '血常规',
    defaultUnit: 'g/L',
    conversions: { 'g/L': 1, 'g/dL': 10 },
    isTrendable: true,
    refRules: [
      {
        sex: 'female',
        ageMin: 18,
        ageMax: 150,
        min: 115,
        max: 150,
        text: '115–150',
      },
    ],
    createdAt: NOW,
    updatedAt: NOW,
  },
  {
    id: 2n,
    code: 'WBC',
    name: '白细胞计数',
    aliases: ['白细胞', 'WBC'],
    category: '血常规',
    defaultUnit: '10^9/L',
    conversions: {},
    isTrendable: true,
    refRules: [
      { sex: 'all', ageMin: 18, ageMax: 150, min: 3.5, max: 9.5, text: '3.5–9.5' },
    ],
    createdAt: NOW,
    updatedAt: NOW,
  },
  {
    id: 3n,
    code: 'PLT',
    name: '血小板计数',
    aliases: ['血小板', 'PLT'],
    category: '血常规',
    defaultUnit: '10^9/L',
    conversions: {},
    isTrendable: true,
    refRules: [
      { sex: 'all', ageMin: 18, ageMax: 150, min: 125, max: 350, text: '125–350' },
    ],
    createdAt: NOW,
    updatedAt: NOW,
  },
];

function makeTask(overrides: Record<string, unknown> = {}) {
  return {
    id: 9n,
    memberId: 1n,
    fileIds: ['21'],
    recordType: 1,
    status: OCR_STATUS_PENDING,
    result: null,
    error: null,
    createdAt: NOW,
    updatedAt: NOW,
    ...overrides,
  };
}

function makeService() {
  const prisma = {
    ocrTask: {
      create: vi.fn(),
      findUnique: vi.fn(),
      update: vi.fn(),
    },
    file: { findMany: vi.fn() },
    metric: { findMany: vi.fn().mockResolvedValue(METRICS) },
  };
  const queue = { enqueue: vi.fn().mockResolvedValue(undefined) };
  const recognizer = { recognize: vi.fn() };
  const service = new OcrService(
    prisma as unknown as PrismaService,
    queue as unknown as OcrQueueService,
    recognizer as unknown as OcrRecognizerService,
  );
  return { prisma, queue, recognizer, service };
}

describe('OcrService', () => {
  describe('createTask', () => {
    it('校验文件归属并创建待处理任务，入队后返回', async () => {
      const { prisma, queue, service } = makeService();
      prisma.file.findMany.mockResolvedValue([
        { id: 21n, ossKey: 'uploads/3/1/a.pdf' },
        { id: 22n, ossKey: 'uploads/3/1/b.pdf' },
      ]);
      prisma.ocrTask.create.mockResolvedValue(makeTask());

      const task = await service.createTask(
        3n,
        { id: 1n },
        { member_id: '1', file_ids: ['21', '22', '21'], record_type: 1 },
      );

      expect(prisma.file.findMany).toHaveBeenCalledWith({
        where: { id: { in: [21n, 22n] } },
      });
      expect(prisma.ocrTask.create).toHaveBeenCalledWith({
        data: {
          memberId: 1n,
          fileIds: ['21', '22'],
          recordType: 1,
          status: OCR_STATUS_PENDING,
        },
      });
      expect(queue.enqueue).toHaveBeenCalledWith(9n);
      expect(task).toMatchObject({
        id: '9',
        memberId: '1',
        recordType: 1,
        status: OCR_STATUS_PENDING,
        result: null,
      });
    });

    it('文件不存在 400；使用其他家庭文件 403', async () => {
      const { prisma, queue, service } = makeService();
      const member = { id: 1n };
      const dto = { member_id: '1', file_ids: ['21'], record_type: 1 };

      prisma.file.findMany.mockResolvedValue([]);
      await expect(service.createTask(3n, member, dto)).rejects.toMatchObject({
        response: { code: 'OCR_FILE_NOT_FOUND' },
      });

      prisma.file.findMany.mockResolvedValue([
        { id: 21n, ossKey: 'uploads/999/1/a.pdf' },
      ]);
      await expect(service.createTask(3n, member, dto)).rejects.toMatchObject({
        response: { code: 'FAMILY_FORBIDDEN' },
      });
      expect(prisma.ocrTask.create).not.toHaveBeenCalled();
      expect(queue.enqueue).not.toHaveBeenCalled();
    });

    it('入队失败时把任务标记为失败并返回（不抛错）', async () => {
      const { prisma, queue, service } = makeService();
      prisma.file.findMany.mockResolvedValue([
        { id: 21n, ossKey: 'uploads/3/1/a.pdf' },
      ]);
      prisma.ocrTask.create.mockResolvedValue(makeTask());
      prisma.ocrTask.update.mockResolvedValue(
        makeTask({
          status: OCR_STATUS_FAILED,
          error: '识别服务暂时不可用，请稍后重试',
        }),
      );
      queue.enqueue.mockRejectedValue(new Error('redis down'));

      const task = await service.createTask(
        3n,
        { id: 1n },
        { member_id: '1', file_ids: ['21'], record_type: 1 },
      );

      expect(prisma.ocrTask.update).toHaveBeenCalledWith({
        where: { id: 9n },
        data: {
          status: OCR_STATUS_FAILED,
          error: '识别服务暂时不可用，请稍后重试',
        },
      });
      expect(task.status).toBe(OCR_STATUS_FAILED);
    });
  });

  describe('getTask', () => {
    it('不存在 404，跨家庭 403，成功返回并解析结果', async () => {
      const { prisma, service } = makeService();
      prisma.ocrTask.findUnique.mockResolvedValue(null);
      await expect(service.getTask(3n, 9n)).rejects.toMatchObject({
        response: { code: 'OCR_TASK_NOT_FOUND' },
      });

      prisma.ocrTask.findUnique.mockResolvedValue({
        ...makeTask(),
        member: { familyId: 999n },
      });
      await expect(service.getTask(3n, 9n)).rejects.toMatchObject({
        response: { code: 'FAMILY_FORBIDDEN' },
      });

      const result: Partial<OcrTaskResult> = {
        recordType: 1,
        items: [],
      };
      prisma.ocrTask.findUnique.mockResolvedValue({
        ...makeTask({ status: OCR_STATUS_SUCCESS, result }),
        member: { familyId: 3n },
      });
      const task = await service.getTask(3n, 9n);
      expect(task.status).toBe(OCR_STATUS_SUCCESS);
      expect(task.result).toEqual({ recordType: 1, items: [] });
    });
  });

  describe('processTask', () => {
    it('识别 → 标准化 → 写回成功状态与结构化结果', async () => {
      const { prisma, recognizer, service } = makeService();
      prisma.ocrTask.findUnique.mockResolvedValue({
        ...makeTask(),
        member: { id: 1n, gender: 2, birthDate: BIRTH },
      });
      recognizer.recognize.mockResolvedValue(buildFakeOcrRawResult(1));
      prisma.ocrTask.update.mockResolvedValue(makeTask());

      await service.processTask(9n);

      expect(prisma.ocrTask.update).toHaveBeenNthCalledWith(1, {
        where: { id: 9n },
        data: { status: OCR_STATUS_PROCESSING, error: null },
      });
      const secondCall = prisma.ocrTask.update.mock.calls[1]?.[0] as {
        data: { status: number; result: OcrTaskResult };
      };
      expect(secondCall.data.status).toBe(OCR_STATUS_SUCCESS);
      expect(secondCall.data.result.recordType).toBe(1);
      expect(secondCall.data.result.items).toHaveLength(3);
      expect(secondCall.data.result.items[0]).toMatchObject({
        metricId: '1',
        name: '血红蛋白',
        valueNum: 100,
        flag: 2,
        confidence: 0.92,
      });
      expect(secondCall.data.result.items[1]?.confidence).toBeCloseTo(0.62);
    });

    it('识别失败时写回失败状态与用户可读错误', async () => {
      const { prisma, recognizer, service } = makeService();
      prisma.ocrTask.findUnique.mockResolvedValue({
        ...makeTask(),
        member: { id: 1n, gender: 2, birthDate: BIRTH },
      });
      recognizer.recognize.mockRejectedValue(new Error('model timeout'));
      prisma.ocrTask.update.mockResolvedValue(makeTask());

      await expect(service.processTask(9n)).resolves.toBeUndefined();

      expect(prisma.ocrTask.update).toHaveBeenLastCalledWith({
        where: { id: 9n },
        data: {
          status: OCR_STATUS_FAILED,
          error: '识别失败，请重试或手动录入',
        },
      });
    });

    it('可向用户展示的识别错误（OcrRecognitionError）直接写入任务 error', async () => {
      const { prisma, recognizer, service } = makeService();
      prisma.ocrTask.findUnique.mockResolvedValue({
        ...makeTask(),
        member: { id: 1n, gender: 2, birthDate: BIRTH },
      });
      recognizer.recognize.mockRejectedValue(
        new OcrRecognitionError('暂不支持旧版 Word（.doc），请另存为 .docx 或 PDF 后重试'),
      );
      prisma.ocrTask.update.mockResolvedValue(makeTask());

      await service.processTask(9n);

      expect(prisma.ocrTask.update).toHaveBeenLastCalledWith({
        where: { id: 9n },
        data: {
          status: OCR_STATUS_FAILED,
          error: '暂不支持旧版 Word（.doc），请另存为 .docx 或 PDF 后重试',
        },
      });
    });

    it('任务不存在或已完成时跳过处理', async () => {
      const { prisma, service } = makeService();
      prisma.ocrTask.findUnique.mockResolvedValue(null);
      await service.processTask(9n);

      prisma.ocrTask.findUnique.mockResolvedValue({
        ...makeTask({ status: OCR_STATUS_SUCCESS }),
        member: { id: 1n, gender: 2, birthDate: BIRTH },
      });
      await service.processTask(9n);
      expect(prisma.ocrTask.update).not.toHaveBeenCalled();
    });
  });
});
