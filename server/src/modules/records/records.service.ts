import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  NotFoundException,
  Optional,
} from '@nestjs/common';
import { Prisma } from '../../generated/prisma/client.js';
import type {
  Member,
  Record as RecordRow,
  RecordItem as RecordItemRow,
} from '../../generated/prisma/client.js';
import { invalidateMemberContext } from '../../common/utils/member-context-cache.js';
import {
  isValidDateOnly,
  parseDateOnly,
} from '../members/member-date.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { RedisService } from '../redis/redis.service.js';
import type { CreateRecordDto } from './dto/create-record.dto.js';
import { RECORD_ITEM_TYPES } from './dto/create-record.dto.js';
import type { ListRecordsQueryDto } from './dto/list-records-query.dto.js';
import type { UpdateRecordDto } from './dto/update-record.dto.js';
import type { RecordItemDto } from './dto/record-item.dto.js';
import {
  normalizeRecordItem,
  type NormalizedRecordItem,
  type NormalizerMetric,
} from './record-item-normalizer.js';

export const RECORD_SOURCE_OCR = 1;
export const RECORD_SOURCE_MANUAL = 2;
export const RECORD_STATUS_CONFIRMED = 2;
export const MAX_RECORD_EXTRA_BYTES = 4000;

export interface RecordAudit {
  userId: bigint;
  ip?: string | null;
  ua?: string | null;
}

export interface PublicRecordItem {
  id: string;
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
  confidence: number | null;
}

export interface PublicRecord {
  id: string;
  memberId: string;
  type: number;
  title: string | null;
  occurredAt: string;
  facility: string | null;
  department: string | null;
  doctor: string | null;
  diagnosis: string | null;
  notes: string | null;
  source: number;
  status: number;
  extra: Record<string, unknown> | null;
  items: PublicRecordItem[];
  createdAt: string;
  updatedAt: string;
}

type OwnedRecord = RecordRow & {
  items: RecordItemRow[];
  member: {
    id: bigint;
    familyId: bigint;
    gender: number;
    birthDate: Date | null;
  };
};

@Injectable()
export class RecordsService {
  constructor(
    private readonly prisma: PrismaService,
    @Optional() private readonly redis?: RedisService,
  ) {}

  async listByMember(
    memberId: bigint,
    query: Pick<ListRecordsQueryDto, 'type' | 'from' | 'to'>,
  ): Promise<PublicRecord[]> {
    const occurredAt: { gte?: Date; lte?: Date } = {};
    if (query.from !== undefined) {
      assertDateOnly(query.from, 'from');
      occurredAt.gte = new Date(`${query.from}T00:00:00+08:00`);
    }
    if (query.to !== undefined) {
      assertDateOnly(query.to, 'to');
      occurredAt.lte = new Date(`${query.to}T23:59:59.999+08:00`);
    }
    if (
      query.from !== undefined &&
      query.to !== undefined &&
      query.from > query.to
    ) {
      throw new BadRequestException({
        code: 'RECORD_INVALID_DATE_RANGE',
        message: '开始日期不能晚于结束日期',
      });
    }

    const rows = await this.prisma.record.findMany({
      where: {
        memberId,
        deletedAt: null,
        ...(query.type !== undefined ? { type: query.type } : {}),
        ...(occurredAt.gte || occurredAt.lte ? { occurredAt } : {}),
      },
      include: { items: { orderBy: { id: 'asc' } } },
      orderBy: [{ occurredAt: 'desc' }, { id: 'desc' }],
    });
    return rows.map((row) => toPublicRecord(row));
  }

  /** 校验记录归属：不存在/已删 404，属于其他家庭 403 */
  async getOwned(familyId: bigint, recordId: bigint): Promise<OwnedRecord> {
    const record = await this.prisma.record.findUnique({
      where: { id: recordId },
      include: {
        items: { orderBy: { id: 'asc' } },
        member: {
          select: { id: true, familyId: true, gender: true, birthDate: true },
        },
      },
    });
    if (!record || record.deletedAt) {
      throw new NotFoundException({
        code: 'RECORD_NOT_FOUND',
        message: '记录不存在',
      });
    }
    if (record.member.familyId !== familyId) {
      throw new ForbiddenException({
        code: 'FAMILY_FORBIDDEN',
        message: '无权访问该记录',
      });
    }
    return record;
  }

  async create(
    member: Pick<Member, 'id' | 'gender' | 'birthDate'>,
    userId: bigint,
    dto: CreateRecordDto,
  ): Promise<RecordRow & { items: RecordItemRow[] }> {
    const occurredAt = parseOccurredAt(dto.occurredAt);
    validateExtra(dto.extra);
    const items = dto.items ?? [];
    const normalizedItems = await this.normalizeItems(
      member,
      items,
      dto.type,
    );

    const created = await this.prisma.record.create({
      data: {
        memberId: member.id,
        type: dto.type,
        title: dto.title ?? null,
        occurredAt,
        facility: dto.facility ?? null,
        department: dto.department ?? null,
        doctor: dto.doctor ?? null,
        diagnosis: dto.diagnosis ?? null,
        notes: dto.notes ?? null,
        source: dto.source ?? RECORD_SOURCE_MANUAL,
        status: RECORD_STATUS_CONFIRMED,
        ...(dto.extra != null
          ? { extra: dto.extra as Prisma.InputJsonValue }
          : {}),
        createdBy: userId,
        ...(normalizedItems.length > 0
          ? { items: { create: normalizedItems } }
          : {}),
      },
      include: { items: { orderBy: { id: 'asc' } } },
    });
    await invalidateMemberContext(this.redis, member.id);
    return created;
  }

  async update(
    familyId: bigint,
    recordId: bigint,
    dto: UpdateRecordDto,
  ): Promise<RecordRow & { items: RecordItemRow[] }> {
    const existing = await this.getOwned(familyId, recordId);
    const data: Prisma.RecordUpdateInput = {};

    if (dto.title !== undefined) data.title = dto.title;
    if (dto.facility !== undefined) data.facility = dto.facility;
    if (dto.department !== undefined) data.department = dto.department;
    if (dto.doctor !== undefined) data.doctor = dto.doctor;
    if (dto.diagnosis !== undefined) data.diagnosis = dto.diagnosis;
    if (dto.notes !== undefined) data.notes = dto.notes;
    if (dto.occurredAt !== undefined) {
      data.occurredAt = parseOccurredAt(dto.occurredAt);
    }
    if (dto.extra !== undefined) {
      validateExtra(dto.extra);
      data.extra =
        dto.extra == null
          ? Prisma.DbNull
          : (dto.extra as Prisma.InputJsonValue);
    }
    if (dto.items !== undefined) {
      const normalized = await this.normalizeItems(
        existing.member,
        dto.items,
        existing.type,
      );
      data.items = {
        deleteMany: {},
        create: normalized,
      };
    }

    if (Object.keys(data).length === 0) {
      return existing;
    }
    const updated = await this.prisma.record.update({
      where: { id: recordId },
      data,
      include: { items: { orderBy: { id: 'asc' } } },
    });
    await invalidateMemberContext(this.redis, existing.member.id);
    return updated;
  }

  async addItem(
    familyId: bigint,
    recordId: bigint,
    dto: RecordItemDto,
  ): Promise<RecordItemRow> {
    const existing = await this.getOwned(familyId, recordId);
    const normalized = await this.normalizeItems(
      existing.member,
      [dto],
      existing.type,
    );
    const first = normalized[0];
    if (!first) {
      throw new BadRequestException({
        code: 'RECORD_ITEM_NAME_REQUIRED',
        message: '指标项内容不能为空',
      });
    }
    const item = await this.prisma.recordItem.create({
      data: { ...first, recordId },
    });
    await invalidateMemberContext(this.redis, existing.member.id);
    return item;
  }

  async confirm(
    familyId: bigint,
    recordId: bigint,
  ): Promise<RecordRow & { items: RecordItemRow[] }> {
    const existing = await this.getOwned(familyId, recordId);
    if (existing.status === RECORD_STATUS_CONFIRMED) return existing;
    return this.prisma.record.update({
      where: { id: recordId },
      data: { status: RECORD_STATUS_CONFIRMED },
      include: { items: { orderBy: { id: 'asc' } } },
    });
  }

  async softDelete(
    familyId: bigint,
    recordId: bigint,
    audit: RecordAudit,
  ): Promise<void> {
    const existing = await this.getOwned(familyId, recordId);
    await this.prisma.$transaction(async (tx) => {
      await tx.record.update({
        where: { id: recordId },
        data: { deletedAt: new Date() },
      });
      await tx.auditLog.create({
        data: {
          userId: audit.userId,
          action: 'record.delete',
          targetType: 'record',
          targetId: recordId,
          ip: audit.ip ?? null,
          ua: audit.ua ?? null,
        },
      });
    });
    await invalidateMemberContext(this.redis, existing.member.id);
  }

  toPublicRecord(
    record: RecordRow & { items?: RecordItemRow[] },
  ): PublicRecord {
    return toPublicRecord(record);
  }

  toPublicItem(item: RecordItemRow): PublicRecordItem {
    return toPublicItem(item);
  }

  private async normalizeItems(
    member: { gender: number; birthDate: Date | null },
    items: RecordItemDto[],
    recordType: number,
  ): Promise<NormalizedRecordItem[]> {
    const supportsItems = (RECORD_ITEM_TYPES as readonly number[]).includes(
      recordType,
    );
    if (items.length > 0 && !supportsItems) {
      throw new BadRequestException({
        code: 'RECORD_ITEMS_NOT_ALLOWED',
        message: '该记录类型不支持指标项',
      });
    }
    if (items.length === 0) {
      if (supportsItems) {
        throw new BadRequestException({
          code: 'RECORD_ITEMS_REQUIRED',
          message: '请至少添加一项指标',
        });
      }
      return [];
    }

    const metricIds = [
      ...new Set(
        items
          .map((item) => item.metricId)
          .filter((id): id is string => typeof id === 'string'),
      ),
    ].map((id) => BigInt(id));
    const metrics =
      metricIds.length > 0
        ? await this.prisma.metric.findMany({
            where: { id: { in: metricIds } },
          })
        : [];
    const metricMap = new Map<string, NormalizerMetric>();
    for (const metric of metrics) {
      metricMap.set(metric.id.toString(), metric);
    }

    return items.map((item) => {
      let metric: NormalizerMetric | null = null;
      if (item.metricId) {
        metric = metricMap.get(item.metricId) ?? null;
        if (!metric) {
          throw new BadRequestException({
            code: 'RECORD_METRIC_NOT_FOUND',
            message: '所选指标不存在或已下线',
          });
        }
      }
      return normalizeRecordItem(item, metric, {
        gender: member.gender,
        birthDate: member.birthDate,
      });
    });
  }
}

function toPublicRecord(
  record: RecordRow & { items?: RecordItemRow[] },
): PublicRecord {
  const extra =
    record.extra &&
    typeof record.extra === 'object' &&
    !Array.isArray(record.extra)
      ? (record.extra as Record<string, unknown>)
      : null;
  return {
    id: record.id.toString(),
    memberId: record.memberId.toString(),
    type: record.type,
    title: record.title,
    occurredAt: record.occurredAt.toISOString(),
    facility: record.facility,
    department: record.department,
    doctor: record.doctor,
    diagnosis: record.diagnosis,
    notes: record.notes,
    source: record.source,
    status: record.status,
    extra,
    items: (record.items ?? []).map(toPublicItem),
    createdAt: record.createdAt.toISOString(),
    updatedAt: record.updatedAt.toISOString(),
  };
}

function toPublicItem(item: RecordItemRow): PublicRecordItem {
  return {
    id: item.id.toString(),
    metricId: item.metricId == null ? null : item.metricId.toString(),
    rawName: item.rawName,
    name: item.name,
    category: item.category,
    valueNum: toNumberOrNull(item.valueNum),
    valueText: item.valueText,
    unit: item.unit,
    refMin: toNumberOrNull(item.refMin),
    refMax: toNumberOrNull(item.refMax),
    refText: item.refText,
    flag: item.flag,
    confidence: toNumberOrNull(item.confidence),
  };
}

function toNumberOrNull(value: unknown): number | null {
  if (value == null) return null;
  if (typeof value === 'number') {
    return Number.isFinite(value) ? value : null;
  }
  if (
    typeof value === 'object' &&
    typeof (value as { toNumber?: unknown }).toNumber === 'function'
  ) {
    const num = (value as { toNumber(): number }).toNumber();
    return Number.isFinite(num) ? num : null;
  }
  const num = Number(value);
  return Number.isFinite(num) ? num : null;
}

function assertDateOnly(value: string, field: string): void {
  if (!isValidDateOnly(value)) {
    throw new BadRequestException({
      code: 'RECORD_INVALID_DATE_RANGE',
      message: `${field} 不是有效日期`,
    });
  }
}

export function parseOccurredAt(value: string): Date {
  const trimmed = value.trim();
  if (/^\d{4}-\d{2}-\d{2}$/.test(trimmed)) {
    if (!isValidDateOnly(trimmed)) {
      throw new BadRequestException({
        code: 'RECORD_INVALID_TIME',
        message: '时间不是有效日期',
      });
    }
    const year = Number(trimmed.slice(0, 4));
    if (year < 1900 || year > 2100) {
      throw new BadRequestException({
        code: 'RECORD_INVALID_TIME',
        message: '时间超出可记录范围',
      });
    }
    return parseDateOnly(trimmed);
  }
  const date = new Date(trimmed);
  if (Number.isNaN(date.getTime())) {
    throw new BadRequestException({
      code: 'RECORD_INVALID_TIME',
      message: '时间格式不正确',
    });
  }
  const year = date.getUTCFullYear();
  if (year < 1900 || year > 2100) {
    throw new BadRequestException({
      code: 'RECORD_INVALID_TIME',
      message: '时间超出可记录范围',
    });
  }
  return date;
}

export function validateExtra(
  extra: Record<string, unknown> | null | undefined,
): void {
  if (extra == null) return;
  if (typeof extra !== 'object' || Array.isArray(extra)) {
    throw new BadRequestException({
      code: 'RECORD_INVALID_EXTRA',
      message: '附加信息必须是对象',
    });
  }
  let serialized: string;
  try {
    serialized = JSON.stringify(extra);
  } catch {
    throw new BadRequestException({
      code: 'RECORD_INVALID_EXTRA',
      message: '附加信息格式不正确',
    });
  }
  if (serialized.length > MAX_RECORD_EXTRA_BYTES) {
    throw new BadRequestException({
      code: 'RECORD_EXTRA_TOO_LARGE',
      message: '附加信息内容过长',
    });
  }
}
