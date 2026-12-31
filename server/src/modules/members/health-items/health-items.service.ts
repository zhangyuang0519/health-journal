import {
  BadRequestException,
  Injectable,
  NotFoundException,
  Optional,
} from '@nestjs/common';
import {
  Prisma,
  type MemberHealthItem,
} from '../../../generated/prisma/client.js';
import { invalidateMemberContext } from '../../../common/utils/member-context-cache.js';
import { PrismaService } from '../../prisma/prisma.service.js';
import { RedisService } from '../../redis/redis.service.js';
import {
  formatDateOnly,
  isValidDateOnly,
  parseDateOnly,
} from '../member-date.js';
import type { CreateHealthItemDto } from './dto/create-health-item.dto.js';
import type { UpdateHealthItemDto } from './dto/update-health-item.dto.js';

export const MAX_DETAIL_BYTES = 2000;

export interface PublicHealthItem {
  id: string;
  type: number;
  name: string;
  detail: Record<string, unknown> | null;
  status: number;
  notedAt: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface HealthItemAudit {
  userId: bigint;
  ip?: string | null;
  ua?: string | null;
}

@Injectable()
export class HealthItemsService {
  constructor(
    private readonly prisma: PrismaService,
    @Optional() private readonly redis?: RedisService,
  ) {}

  async list(memberId: bigint): Promise<MemberHealthItem[]> {
    return this.prisma.memberHealthItem.findMany({
      where: { memberId, deletedAt: null },
      orderBy: [{ type: 'asc' }, { id: 'asc' }],
    });
  }

  async get(memberId: bigint, id: bigint): Promise<MemberHealthItem> {
    const item = await this.prisma.memberHealthItem.findFirst({
      where: { id, memberId, deletedAt: null },
    });
    if (!item) throw healthItemNotFound();
    return item;
  }

  async create(
    memberId: bigint,
    dto: CreateHealthItemDto,
  ): Promise<MemberHealthItem> {
    validateDetail(dto.detail);
    const item = await this.prisma.memberHealthItem.create({
      data: {
        memberId,
        type: dto.type,
        name: dto.name,
        ...(dto.detail != null
          ? { detail: dto.detail as Prisma.InputJsonValue }
          : {}),
        status: dto.status ?? 1,
        notedAt: parseNotedAt(dto.notedAt),
      },
    });
    await invalidateMemberContext(this.redis, memberId);
    return item;
  }

  async update(
    memberId: bigint,
    id: bigint,
    dto: UpdateHealthItemDto,
  ): Promise<MemberHealthItem> {
    const existing = await this.get(memberId, id);
    const data: {
      type?: number;
      name?: string;
      detail?: Prisma.InputJsonValue | typeof Prisma.DbNull;
      status?: number;
      notedAt?: Date | null;
    } = {};

    if (dto.type !== undefined) data.type = dto.type;
    if (dto.name !== undefined) data.name = dto.name;
    if (dto.detail !== undefined) {
      validateDetail(dto.detail);
      data.detail =
        dto.detail == null
          ? Prisma.DbNull
          : (dto.detail as Prisma.InputJsonValue);
    }
    if (dto.status !== undefined && dto.status !== null) {
      data.status = dto.status;
    }
    if (dto.notedAt !== undefined) {
      data.notedAt = parseNotedAt(dto.notedAt);
    }
    if (Object.keys(data).length === 0) return existing;
    const item = await this.prisma.memberHealthItem.update({
      where: { id },
      data,
    });
    await invalidateMemberContext(this.redis, memberId);
    return item;
  }

  async softDelete(
    memberId: bigint,
    id: bigint,
    audit: HealthItemAudit,
  ): Promise<void> {
    await this.get(memberId, id);
    await this.prisma.$transaction(async (tx) => {
      await tx.memberHealthItem.update({
        where: { id },
        data: { deletedAt: new Date() },
      });
      await tx.auditLog.create({
        data: {
          userId: audit.userId,
          action: 'health_item.delete',
          targetType: 'member_health_item',
          targetId: id,
          ip: audit.ip ?? null,
          ua: audit.ua ?? null,
        },
      });
    });
    await invalidateMemberContext(this.redis, memberId);
  }

  toPublic(item: MemberHealthItem): PublicHealthItem {
    const detail =
      item.detail &&
      typeof item.detail === 'object' &&
      !Array.isArray(item.detail)
        ? (item.detail as Record<string, unknown>)
        : null;
    return {
      id: item.id.toString(),
      type: item.type,
      name: item.name,
      detail,
      status: item.status,
      notedAt: item.notedAt ? formatDateOnly(item.notedAt) : null,
      createdAt: item.createdAt.toISOString(),
      updatedAt: item.updatedAt.toISOString(),
    };
  }
}

function validateDetail(detail: Record<string, unknown> | null | undefined) {
  if (detail == null) return;
  if (typeof detail !== 'object' || Array.isArray(detail)) {
    throw new BadRequestException({
      code: 'HEALTH_ITEM_INVALID_DETAIL',
      message: '详情必须是对象',
    });
  }
  let serialized: string;
  try {
    serialized = JSON.stringify(detail);
  } catch {
    throw new BadRequestException({
      code: 'HEALTH_ITEM_INVALID_DETAIL',
      message: '详情格式不正确',
    });
  }
  if (serialized.length > MAX_DETAIL_BYTES) {
    throw new BadRequestException({
      code: 'HEALTH_ITEM_DETAIL_TOO_LARGE',
      message: '详情内容过长',
    });
  }
}

function parseNotedAt(value: string | null | undefined): Date | null {
  if (value == null) return null;
  const trimmed = value.trim();
  if (trimmed.length === 0) return null;
  if (!isValidDateOnly(trimmed)) {
    throw new BadRequestException({
      code: 'HEALTH_ITEM_INVALID_DATE',
      message: '日期不是有效日期',
    });
  }
  return parseDateOnly(trimmed);
}

function healthItemNotFound(): NotFoundException {
  return new NotFoundException({
    code: 'HEALTH_ITEM_NOT_FOUND',
    message: '健康档案项不存在',
  });
}
