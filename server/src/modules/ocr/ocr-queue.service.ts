import { Injectable, Logger, OnModuleDestroy } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Queue, Worker } from 'bullmq';
import { Redis } from 'ioredis';

export const OCR_QUEUE_NAME = 'ocr-recognition';

type OcrJobProcessor = (taskId: bigint) => Promise<void>;

/**
 * OCR 识别任务队列（BullMQ + Redis）。
 * Queue 与 Worker 使用独立连接（Worker 阻塞式取任务，不能与命令连接共用）。
 */
@Injectable()
export class OcrQueueService implements OnModuleDestroy {
  private readonly logger = new Logger(OcrQueueService.name);
  private queue?: Queue;
  private worker?: Worker;
  private queueConnection?: Redis;
  private workerConnection?: Redis;

  constructor(private readonly config: ConfigService) {}

  start(processor: OcrJobProcessor): void {
    if (this.queue) return;
    const redisUrl =
      this.config.get<string>('REDIS_URL') ?? 'redis://localhost:6379';
    const queueName =
      this.config.get<string>('OCR_QUEUE_NAME')?.trim() || OCR_QUEUE_NAME;
    this.queueConnection = new Redis(redisUrl, {
      maxRetriesPerRequest: null,
    });
    this.queueConnection.on('error', () => undefined);
    this.workerConnection = new Redis(redisUrl, {
      maxRetriesPerRequest: null,
    });
    this.workerConnection.on('error', () => undefined);
    this.queue = new Queue(queueName, {
      connection: this.queueConnection,
    });
    this.worker = new Worker(
      queueName,
      async (job) => {
        const raw = (job.data as { taskId?: unknown } | undefined)?.taskId;
        if (typeof raw !== 'string' || !/^\d+$/.test(raw)) return;
        await processor(BigInt(raw));
      },
      { connection: this.workerConnection },
    );
    this.worker.on('error', () => undefined);
    this.worker.on('failed', (job, error) => {
      this.logger.warn(
        `OCR 队列作业失败 job=${job?.id ?? 'unknown'} ${error.name}`,
      );
    });
  }

  async enqueue(taskId: bigint): Promise<void> {
    if (!this.queue) throw new Error('OCR queue not started');
    await this.queue.add(
      'recognize',
      { taskId: taskId.toString() },
      { attempts: 1, removeOnComplete: 100, removeOnFail: 100 },
    );
  }

  async onModuleDestroy(): Promise<void> {
    await this.worker?.close().catch(() => undefined);
    await this.queue?.close().catch(() => undefined);
    await this.queueConnection?.quit().catch(() => undefined);
    await this.workerConnection?.quit().catch(() => undefined);
  }
}
