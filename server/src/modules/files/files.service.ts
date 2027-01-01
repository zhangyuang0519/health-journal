import {
  BadRequestException,
  Injectable,
  ServiceUnavailableException,
} from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import type { File as FileRow } from '../../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { StorageService } from '../storage/storage.service.js';
import type { CompleteUploadDto } from './dto/complete-upload.dto.js';
import type { CreateUploadTicketDto } from './dto/create-upload-ticket.dto.js';

export const MAX_UPLOAD_BYTES = 10 * 1024 * 1024;
export const UPLOAD_URL_TTL_SECONDS = 900;

/** 支持的文件类型：图片（拍照/相册）、PDF、Word（.docx/.doc） */
export const EXTENSION_MIME: Record<string, string> = {
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  png: 'image/png',
  webp: 'image/webp',
  heic: 'image/heic',
  heif: 'image/heif',
  pdf: 'application/pdf',
  doc: 'application/msword',
  docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
};

export const MIME_EXTENSION: Record<string, string> = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
  'image/heic': 'heic',
  'image/heif': 'heif',
  'application/pdf': 'pdf',
  'application/msword': 'doc',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
    'docx',
};

const OSS_KEY_PATTERN = /^uploads\/\d+\/\d+\/[0-9a-f-]{36}\.[a-z0-9]+$/;

export interface PublicFile {
  id: string;
  ossKey: string;
  mime: string;
  sizeBytes: number;
  sha256: string;
  createdAt: string;
}

export interface UploadTicket {
  ossKey: string;
  uploadUrl: string;
  method: 'PUT';
  mime: string;
  expiresInSeconds: number;
  maxSizeBytes: number;
}

@Injectable()
export class FilesService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly storage: StorageService,
  ) {}

  async createUploadTicket(
    familyId: bigint,
    memberId: bigint,
    dto: CreateUploadTicketDto,
  ): Promise<UploadTicket> {
    const { mime, ext } = resolveUploadType(dto.file_name, dto.mime);
    if (dto.size_bytes != null && dto.size_bytes > MAX_UPLOAD_BYTES) {
      throw fileTooLarge();
    }
    const ossKey = `uploads/${familyId.toString()}/${memberId.toString()}/${randomUUID()}.${ext}`;
    let uploadUrl: string;
    try {
      uploadUrl = await this.storage.createUploadUrl(
        ossKey,
        UPLOAD_URL_TTL_SECONDS,
      );
    } catch {
      throw storageUnavailable();
    }
    return {
      ossKey,
      uploadUrl,
      method: 'PUT',
      mime,
      expiresInSeconds: UPLOAD_URL_TTL_SECONDS,
      maxSizeBytes: MAX_UPLOAD_BYTES,
    };
  }

  async completeUpload(
    familyId: bigint,
    memberId: bigint,
    userId: bigint,
    dto: CompleteUploadDto,
  ): Promise<PublicFile> {
    const ossKey = dto.oss_key;
    const expectedPrefix = `uploads/${familyId.toString()}/${memberId.toString()}/`;
    if (!OSS_KEY_PATTERN.test(ossKey) || !ossKey.startsWith(expectedPrefix)) {
      throw new BadRequestException({
        code: 'FILE_INVALID_KEY',
        message: '上传凭证与当前成员不匹配',
      });
    }
    const ext = ossKey.slice(ossKey.lastIndexOf('.') + 1).toLowerCase();
    const mime = EXTENSION_MIME[ext];
    if (!mime) {
      throw new BadRequestException({
        code: 'FILE_TYPE_NOT_ALLOWED',
        message: '不支持的文件类型',
      });
    }

    const existing = await this.prisma.file.findFirst({ where: { ossKey } });
    if (existing) return toPublicFile(existing);

    let stat: { size: number } | null;
    try {
      stat = await this.storage.statObject(ossKey);
    } catch {
      throw storageUnavailable();
    }
    if (!stat) {
      throw new BadRequestException({
        code: 'FILE_NOT_UPLOADED',
        message: '文件尚未上传完成，请重新上传',
      });
    }
    if (stat.size <= 0) {
      throw new BadRequestException({
        code: 'FILE_EMPTY',
        message: '文件内容为空，请重新选择',
      });
    }
    if (stat.size > MAX_UPLOAD_BYTES) {
      throw fileTooLarge();
    }

    let sha256: string;
    try {
      sha256 = await this.storage.getObjectSha256(ossKey);
    } catch {
      throw storageUnavailable();
    }
    const created = await this.prisma.file.create({
      data: {
        uploaderUserId: userId,
        ossKey,
        mime,
        sizeBytes: stat.size,
        sha256,
      },
    });
    return toPublicFile(created);
  }
}

/** 解析并校验允许上传的文件类型；不支持的扩展名/MIME 抛 400 */
export function resolveUploadType(
  fileName: string,
  providedMime?: string | null,
): { mime: string; ext: string } {
  const extFromName = extensionOf(fileName);
  const declared = providedMime?.trim().toLowerCase();
  const mime =
    declared && MIME_EXTENSION[declared]
      ? declared
      : extFromName
        ? EXTENSION_MIME[extFromName]
        : undefined;
  if (!mime) {
    throw new BadRequestException({
      code: 'FILE_TYPE_NOT_ALLOWED',
      message: '仅支持图片（JPG/PNG/WebP/HEIC）、PDF、Word 文档',
    });
  }
  const ext = MIME_EXTENSION[mime];
  if (!ext) {
    throw new BadRequestException({
      code: 'FILE_TYPE_NOT_ALLOWED',
      message: '仅支持图片（JPG/PNG/WebP/HEIC）、PDF、Word 文档',
    });
  }
  return { mime, ext };
}

function extensionOf(fileName: string): string | null {
  const trimmed = fileName.trim().toLowerCase();
  const dot = trimmed.lastIndexOf('.');
  if (dot <= 0 || dot === trimmed.length - 1) return null;
  const ext = trimmed.slice(dot + 1);
  return /^[a-z0-9]{1,8}$/.test(ext) ? ext : null;
}

function fileTooLarge(): BadRequestException {
  return new BadRequestException({
    code: 'FILE_TOO_LARGE',
    message: '单个文件不能超过 10MB',
  });
}

function storageUnavailable(): ServiceUnavailableException {
  return new ServiceUnavailableException({
    code: 'STORAGE_UNAVAILABLE',
    message: '存储服务暂时不可用，请稍后重试',
  });
}

function toPublicFile(file: FileRow): PublicFile {
  return {
    id: file.id.toString(),
    ossKey: file.ossKey,
    mime: file.mime,
    sizeBytes: file.sizeBytes,
    sha256: file.sha256,
    createdAt: file.createdAt.toISOString(),
  };
}
