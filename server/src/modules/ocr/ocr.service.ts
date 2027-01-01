import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  Logger,
  NotFoundException,
  OnModuleInit,
} from '@nestjs/common';
import { Prisma } from '../../generated/prisma/client.js';
import type { Member, OcrTask } from '../../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import type { CreateOcrTaskDto } from './dto/create-ocr-task.dto.js';
import { normalizeOcrResult } from './ocr-normalizer.js';
import { OcrQueueService } from './ocr-queue.service.js';
import { OcrRecognitionError } from './ocr-recognition.error.js';
import { OcrRecognizerService } from './ocr-recognizer.service.js';
import {
  OCR_STATUS_FAILED,
  OCR_STATUS_PENDING,
  OCR_STATUS_PROCESSING,
  OCR_STATUS_SUCCESS,
  type OcrTaskResult,
} from './ocr.types.js';

export interface PublicOcrTask {
  id: string;
  memberId: string;
  recordType: number | null;
  status: number;
  result: OcrTaskResult | null;
  error: string | null;
  createdAt: string;
  updatedAt: string;
}

@Injectable()
export class OcrService implements OnModuleInit {
  private readonly logger = new Logger(OcrService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly queue: OcrQueueService,
    private readonly recognizer: OcrRecognizerService,
  ) {}

  onModuleInit(): void {
    this.queue.start((taskId) => this.processTask(taskId));
  }

  async createTask(
    familyId: bigint,
    member: Pick<Member, 'id'>,
    dto: CreateOcrTaskDto,
  ): Promise<PublicOcrTask> {
    const fileIds = [...new Set(dto.file_ids)].map((id) => BigInt(id));
    const files = await this.prisma.file.findMany({
      where: { id: { in: fileIds } },
    });
    if (files.length !== fileIds.length) {
      throw new BadRequestException({
        code: 'OCR_FILE_NOT_FOUND',
        message: '文件不存在，请重新上传',
      });
    }
    const prefix = `uploads/${familyId.toString()}/`;
    for (const file of files) {
      if (!file.ossKey.startsWith(prefix)) {
        throw new ForbiddenException({
          code: 'FAMILY_FORBIDDEN',
          message: '无权使用该文件',
        });
      }
    }

    const task = await this.prisma.ocrTask.create({
      data: {
        memberId: member.id,
        fileIds: fileIds.map((id) => id.toString()),
        recordType: dto.record_type,
        status: OCR_STATUS_PENDING,
      },
    });

    try {
      await this.queue.enqueue(task.id);
    } catch {
      this.logger.warn(`OCR 任务入队失败 task=${task.id.toString()}`);
      const failed = await this.prisma.ocrTask.update({
        where: { id: task.id },
        data: {
          status: OCR_STATUS_FAILED,
          error: '识别服务暂时不可用，请稍后重试',
        },
      });
      return toPublicTask(failed);
    }
    return toPublicTask(task);
  }

  async getTask(familyId: bigint, taskId: bigint): Promise<PublicOcrTask> {
    const task = await this.prisma.ocrTask.findUnique({
      where: { id: taskId },
      include: { member: { select: { familyId: true } } },
    });
    if (!task) {
      throw new NotFoundException({
        code: 'OCR_TASK_NOT_FOUND',
        message: '识别任务不存在',
      });
    }
    if (task.member.familyId !== familyId) {
      throw new ForbiddenException({
        code: 'FAMILY_FORBIDDEN',
        message: '无权访问该识别任务',
      });
    }
    return toPublicTask(task);
  }

  /** Worker 实际处理：识别（16A 假结果）→ 标准化 → 写回任务状态与结果 */
  async processTask(taskId: bigint): Promise<void> {
    const task = await this.prisma.ocrTask.findUnique({
      where: { id: taskId },
      include: {
        member: { select: { id: true, gender: true, birthDate: true } },
      },
    });
    if (!task || task.status === OCR_STATUS_SUCCESS) return;

    await this.prisma.ocrTask.update({
      where: { id: taskId },
      data: { status: OCR_STATUS_PROCESSING, error: null },
    });
    try {
      const recordType = task.recordType ?? 1;
      const fileIds = Array.isArray(task.fileIds)
        ? task.fileIds
            .filter(
              (id): id is string | number =>
                typeof id === 'string' || typeof id === 'number',
            )
            .map((id) => String(id))
        : [];
      const raw = await this.recognizer.recognize({
        recordType,
        memberId: task.member.id,
        fileIds,
      });
      const metrics = await this.prisma.metric.findMany({
        orderBy: { id: 'asc' },
      });
      const result = normalizeOcrResult(
        recordType,
        raw,
        { gender: task.member.gender, birthDate: task.member.birthDate },
        metrics,
      );
      await this.prisma.ocrTask.update({
        where: { id: taskId },
        data: {
          status: OCR_STATUS_SUCCESS,
          result: result as unknown as Prisma.InputJsonValue,
          error: null,
        },
      });
    } catch (error) {
      const userMessage =
        error instanceof OcrRecognitionError
          ? error.userMessage
          : '识别失败，请重试或手动录入';
      this.logger.error(
        `OCR 任务处理失败 task=${taskId.toString()} ${error instanceof Error ? error.name : 'UnknownError'}`,
      );
      await this.prisma.ocrTask.update({
        where: { id: taskId },
        data: {
          status: OCR_STATUS_FAILED,
          error: userMessage,
        },
      });
    }
  }
}

function toPublicTask(
  task: OcrTask & { member?: { familyId: bigint } },
): PublicOcrTask {
  const result =
    task.result &&
    typeof task.result === 'object' &&
    !Array.isArray(task.result)
      ? (task.result as unknown as OcrTaskResult)
      : null;
  return {
    id: task.id.toString(),
    memberId: task.memberId.toString(),
    recordType: task.recordType,
    status: task.status,
    result,
    error: task.error,
    createdAt: task.createdAt.toISOString(),
    updatedAt: task.updatedAt.toISOString(),
  };
}
