import {
  BadRequestException,
  ForbiddenException,
  HttpException,
  HttpStatus,
  Injectable,
  NotFoundException,
  Optional,
} from '@nestjs/common';
import type { Member } from '../../generated/prisma/client.js';
import { CryptoService } from '../../common/crypto/crypto.service.js';
import { invalidateMemberContext } from '../../common/utils/member-context-cache.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { RedisService } from '../redis/redis.service.js';
import type {
  CreateMemberDto,
  EmergencyContactDto,
} from './dto/create-member.dto.js';
import type { UpdateMemberDto } from './dto/update-member.dto.js';
import {
  formatDateOnly,
  isFutureDateOnly,
  isValidDateOnly,
  isUnder14,
  parseDateOnly,
} from './member-date.js';

export const MAX_MEMBERS_PER_FAMILY = 8;
export const GUARDIAN_CONSENT_TYPE = 3;
export const GUARDIAN_CONSENT_VERSION = '1.0';

export interface PublicMember {
  id: string;
  name: string;
  gender: number;
  birthDate: string | null;
  heightCm: number | null;
  weightKg: number | null;
  bloodType: number | null;
  relation: string | null;
  isManaged: boolean;
  isChild: boolean;
  emergencyContact: EmergencyContactDto | null;
  createdAt: string;
  updatedAt: string;
}

export interface MemberWriteContext {
  userId: bigint;
  ip?: string | null;
  ua?: string | null;
}

@Injectable()
export class MembersService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly crypto: CryptoService,
    @Optional() private readonly redis?: RedisService,
  ) {}

  async list(familyId: bigint): Promise<Member[]> {
    return this.prisma.member.findMany({
      where: { familyId, deletedAt: null },
      orderBy: { id: 'asc' },
    });
  }

  async get(familyId: bigint, id: bigint): Promise<Member> {
    const member = await this.prisma.member.findFirst({
      where: { id, familyId, deletedAt: null },
    });
    if (!member) throw memberNotFound();
    return member;
  }

  /** 供非 /members/:id 路由校验 member_id 归属：不存在 404，属于其他家庭 403 */
  async getForFamily(familyId: bigint, id: bigint): Promise<Member> {
    const member = await this.prisma.member.findFirst({
      where: { id, deletedAt: null },
      select: { id: true, familyId: true },
    });
    if (!member) throw memberNotFound();
    if (member.familyId !== familyId) {
      throw new ForbiddenException({
        code: 'FAMILY_FORBIDDEN',
        message: '无权访问该成员',
      });
    }
    return this.get(familyId, id);
  }

  async create(
    familyId: bigint,
    dto: CreateMemberDto,
    context: MemberWriteContext,
  ): Promise<Member> {
    const count = await this.prisma.member.count({
      where: { familyId, deletedAt: null },
    });
    if (count >= MAX_MEMBERS_PER_FAMILY) {
      throw new HttpException(
        {
          code: 'MEMBER_LIMIT_EXCEEDED',
          message: `每个家庭最多 ${MAX_MEMBERS_PER_FAMILY} 位成员`,
        },
        HttpStatus.CONFLICT,
      );
    }

    const birth = this.parseBirthDateInput(dto.birthDate);
    if (birth.isChild && dto.guardianConfirmed !== true) {
      throw guardianConfirmRequired();
    }

    const data = {
      familyId,
      name: dto.name,
      relation: normalizeRelation(dto.relation),
      gender: dto.gender ?? 0,
      birthDate: birth.date,
      heightCm: dto.heightCm ?? null,
      weightKg: dto.weightKg ?? null,
      bloodType: dto.bloodType ?? null,
      isManaged: dto.isManaged ?? false,
      emergencyContactEnc: this.encryptEmergencyContact(dto.emergencyContact),
    };

    const member = birth.isChild
      ? await this.prisma.$transaction(async (tx) => {
          const created = await tx.member.create({ data });
          await tx.userConsent.create({
            data: guardianConsentData(context),
          });
          return created;
        })
      : await this.prisma.member.create({ data });
    await invalidateMemberContext(this.redis, member.id);
    return member;
  }

  async update(
    familyId: bigint,
    id: bigint,
    dto: UpdateMemberDto,
    context: MemberWriteContext,
  ): Promise<Member> {
    const existing = await this.get(familyId, id);
    const data: {
      name?: string;
      relation?: string | null;
      gender?: number;
      birthDate?: Date | null;
      heightCm?: number | null;
      weightKg?: number | null;
      bloodType?: number | null;
      isManaged?: boolean;
      emergencyContactEnc?: string | null;
    } = {};

    if (dto.name !== undefined) data.name = dto.name;
    if (dto.relation !== undefined) {
      data.relation = normalizeRelation(dto.relation);
    }
    if (dto.gender !== undefined && dto.gender !== null) {
      data.gender = dto.gender;
    }
    if (dto.heightCm !== undefined) data.heightCm = dto.heightCm;
    if (dto.weightKg !== undefined) data.weightKg = dto.weightKg;
    if (dto.bloodType !== undefined) data.bloodType = dto.bloodType;
    if (dto.isManaged !== undefined && dto.isManaged !== null) {
      data.isManaged = dto.isManaged;
    }
    if (dto.emergencyContact !== undefined) {
      data.emergencyContactEnc = this.encryptEmergencyContact(
        dto.emergencyContact,
      );
    }

    let requiresGuardianConsent = false;
    if (dto.birthDate !== undefined) {
      const birth = this.parseBirthDateInput(dto.birthDate);
      const existingBirth = existing.birthDate
        ? formatDateOnly(existing.birthDate)
        : null;
      data.birthDate = birth.date;
      // 只有出生日期变化且结果为儿童时，才要求重新勾选监护人确认
      if (birth.isChild && birth.normalized !== existingBirth) {
        if (dto.guardianConfirmed !== true) {
          throw guardianConfirmRequired();
        }
        requiresGuardianConsent = true;
      }
    }

    if (Object.keys(data).length === 0) return existing;

    const member = requiresGuardianConsent
      ? await this.prisma.$transaction(async (tx) => {
          const updated = await tx.member.update({ where: { id }, data });
          await tx.userConsent.create({
            data: guardianConsentData(context),
          });
          return updated;
        })
      : await this.prisma.member.update({ where: { id }, data });
    await invalidateMemberContext(this.redis, id);
    return member;
  }

  /** 软删除成员：清空所有账号对该成员的当前选择，并写审计日志（AGENTS §4） */
  async softDelete(
    familyId: bigint,
    id: bigint,
    audit: MemberWriteContext,
  ): Promise<void> {
    await this.get(familyId, id);
    await this.prisma.$transaction(async (tx) => {
      await tx.member.update({
        where: { id },
        data: { deletedAt: new Date() },
      });
      await tx.user.updateMany({
        where: { currentMemberId: id },
        data: { currentMemberId: null },
      });
      await tx.auditLog.create({
        data: {
          userId: audit.userId,
          action: 'member.delete',
          targetType: 'member',
          targetId: id,
          ip: audit.ip ?? null,
          ua: audit.ua ?? null,
        },
      });
    });
    await invalidateMemberContext(this.redis, id);
  }

  toPublic(member: Member): PublicMember {
    return {
      id: member.id.toString(),
      name: member.name,
      gender: member.gender,
      birthDate: member.birthDate ? formatDateOnly(member.birthDate) : null,
      heightCm: toNumberOrNull(member.heightCm),
      weightKg: toNumberOrNull(member.weightKg),
      bloodType: member.bloodType,
      relation: member.relation,
      isManaged: member.isManaged,
      isChild: member.birthDate ? isUnder14(member.birthDate) : false,
      emergencyContact: this.decryptEmergencyContact(
        member.emergencyContactEnc,
      ),
      createdAt: member.createdAt.toISOString(),
      updatedAt: member.updatedAt.toISOString(),
    };
  }

  private parseBirthDateInput(value: string | null | undefined): {
    normalized: string | null;
    date: Date | null;
    isChild: boolean;
  } {
    if (value == null) {
      return { normalized: null, date: null, isChild: false };
    }
    const trimmed = value.trim();
    if (trimmed.length === 0) {
      return { normalized: null, date: null, isChild: false };
    }
    if (!isValidDateOnly(trimmed)) {
      throw new BadRequestException({
        code: 'MEMBER_INVALID_BIRTH_DATE',
        message: '出生日期不是有效日期',
      });
    }
    if (isFutureDateOnly(trimmed)) {
      throw new BadRequestException({
        code: 'MEMBER_INVALID_BIRTH_DATE',
        message: '出生日期不能晚于今天',
      });
    }
    const date = parseDateOnly(trimmed);
    return { normalized: trimmed, date, isChild: isUnder14(date) };
  }

  private encryptEmergencyContact(
    contact: EmergencyContactDto | null | undefined,
  ): string | null {
    if (!contact) return null;
    return this.crypto.encrypt(
      JSON.stringify({ name: contact.name, phone: contact.phone }),
    );
  }

  private decryptEmergencyContact(
    encrypted: string | null,
  ): EmergencyContactDto | null {
    if (!encrypted) return null;
    try {
      const parsed = JSON.parse(this.crypto.decrypt(encrypted)) as {
        name?: unknown;
        phone?: unknown;
      };
      if (typeof parsed.name !== 'string' || typeof parsed.phone !== 'string') {
        return null;
      }
      return { name: parsed.name, phone: parsed.phone };
    } catch {
      return null;
    }
  }
}

function normalizeRelation(relation: string | null | undefined): string | null {
  if (relation == null) return null;
  const trimmed = relation.trim();
  return trimmed.length > 0 ? trimmed : null;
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

function guardianConsentData(context: MemberWriteContext) {
  return {
    userId: context.userId,
    consentType: GUARDIAN_CONSENT_TYPE,
    version: GUARDIAN_CONSENT_VERSION,
    ip: context.ip ?? null,
  };
}

function guardianConfirmRequired(): BadRequestException {
  return new BadRequestException({
    code: 'GUARDIAN_CONFIRM_REQUIRED',
    message: '未满 14 周岁儿童档案需先勾选监护人确认',
  });
}

function memberNotFound(): NotFoundException {
  return new NotFoundException({
    code: 'MEMBER_NOT_FOUND',
    message: '成员不存在',
  });
}
