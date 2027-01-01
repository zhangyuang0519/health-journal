import { Injectable, Logger, OnModuleInit } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Client } from 'minio';
import { createHash } from 'node:crypto';

/**
 * 对象存储（本地 MinIO，S3 兼容；生产切阿里云 OSS 时替换实现）。
 * 桶保持私有：客户端只能通过后端签发的短时效 PUT URL 上传，读取不经客户端。
 */
@Injectable()
export class StorageService implements OnModuleInit {
  private readonly logger = new Logger(StorageService.name);
  private readonly client: Client;
  private readonly bucket: string;
  private bucketReady?: Promise<void>;

  constructor(private readonly config: ConfigService) {
    const endPoint = this.config.get<string>('MINIO_ENDPOINT') || 'localhost';
    const port = Number(this.config.get<string>('MINIO_PORT') ?? 9000);
    const useSSL =
      (this.config.get<string>('MINIO_USE_SSL') ?? 'false') === 'true';
    const accessKey =
      this.config.get<string>('MINIO_ACCESS_KEY') || 'minioadmin';
    const secretKey =
      this.config.get<string>('MINIO_SECRET_KEY') || 'minioadmin_dev';
    this.bucket =
      this.config.get<string>('MINIO_BUCKET') || 'health-journal-private';
    this.client = new Client({ endPoint, port, useSSL, accessKey, secretKey });
  }

  async onModuleInit(): Promise<void> {
    try {
      await this.ensureBucket();
    } catch {
      // 启动时 MinIO 未就绪不阻塞服务；首次上传时会重试建桶
      this.logger.warn('对象存储初始化失败，将在首次上传时重试');
    }
  }

  private ensureBucket(): Promise<void> {
    if (!this.bucketReady) {
      this.bucketReady = (async () => {
        const exists = await this.client.bucketExists(this.bucket);
        if (!exists) {
          await this.client.makeBucket(this.bucket);
        }
      })().catch((error: unknown) => {
        this.bucketReady = undefined;
        throw error;
      });
    }
    return this.bucketReady;
  }

  /** 签发限定对象键、短时效的直传 PUT URL（默认 15 分钟） */
  async createUploadUrl(
    ossKey: string,
    expiresInSeconds: number,
  ): Promise<string> {
    await this.ensureBucket();
    return this.client.presignedPutObject(
      this.bucket,
      ossKey,
      expiresInSeconds,
    );
  }

  async statObject(ossKey: string): Promise<{ size: number } | null> {
    try {
      const stat = await this.client.statObject(this.bucket, ossKey);
      return { size: stat.size };
    } catch (error) {
      if (isNotFound(error)) return null;
      throw error;
    }
  }

  /** 读取对象全部字节（单文件 ≤10MB，内存可控；仅 Worker 识别时使用，不下发客户端） */
  async getObjectBuffer(ossKey: string): Promise<Buffer> {
    const stream = await this.client.getObject(this.bucket, ossKey);
    const chunks: Buffer[] = [];
    for await (const chunk of stream) {
      chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
    }
    return Buffer.concat(chunks);
  }

  /** 计算对象 SHA-256 */
  async getObjectSha256(ossKey: string): Promise<string> {
    const buffer = await this.getObjectBuffer(ossKey);
    return createHash('sha256').update(buffer).digest('hex');
  }
}

function isNotFound(error: unknown): boolean {
  if (typeof error !== 'object' || error === null) return false;
  const candidate = error as { code?: unknown; statusCode?: unknown };
  return (
    candidate.code === 'NoSuchKey' ||
    candidate.code === 'NotFound' ||
    candidate.statusCode === 404
  );
}
