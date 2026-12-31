import {
  HttpException,
  HttpStatus,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import type { Member } from '../../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import type { CreateMemberDto } from './dto/create-member.dto.js';
import type { UpdateMemberDto } from './dto/update-member.dto.js';

export const MAX_MEMBERS_PER_FAMILY = 8;

export interface PublicMember {
  id: string;
  name: string;
  gender: number;
  relation: string | null;
  isManaged: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface MemberDeleteAudit {
  userId: bigint;
  ip?: string | null;
  ua?: string | null;
}

@Injectable()
export class MembersService {
  constructor(private readonly prisma: PrismaService) {}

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

  async create(familyId: bigint, dto: CreateMemberDto): Promise<Member> {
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

    return this.prisma.member.create({
      data: {
        familyId,
        name: dto.name,
        relation: normalizeRelation(dto.relation),
        gender: dto.gender ?? 0,
        isManaged: dto.isManaged ?? false,
      },
    });
  }

  async update(
    familyId: bigint,
    id: bigint,
    dto: UpdateMemberDto,
  ): Promise<Member> {
    const existing = await this.get(familyId, id);
    const data: {
      name?: string;
      relation?: string | null;
      gender?: number;
      isManaged?: boolean;
    } = {};
    if (dto.name !== undefined) data.name = dto.name;
    if (dto.relation !== undefined) {
      data.relation = normalizeRelation(dto.relation);
    }
    if (dto.gender !== undefined) data.gender = dto.gender;
    if (dto.isManaged !== undefined) data.isManaged = dto.isManaged;

    if (Object.keys(data).length === 0) return existing;
    return this.prisma.member.update({ where: { id }, data });
  }

  /** 软删除成员：清空所有账号对该成员的当前选择，并写审计日志（AGENTS §4） */
  async softDelete(
    familyId: bigint,
    id: bigint,
    audit: MemberDeleteAudit,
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
  }

  toPublic(member: Member): PublicMember {
    return {
      id: member.id.toString(),
      name: member.name,
      gender: member.gender,
      relation: member.relation,
      isManaged: member.isManaged,
      createdAt: member.createdAt.toISOString(),
      updatedAt: member.updatedAt.toISOString(),
    };
  }
}

function normalizeRelation(relation: string | null | undefined): string | null {
  if (relation == null) return null;
  const trimmed = relation.trim();
  return trimmed.length > 0 ? trimmed : null;
}

function memberNotFound(): NotFoundException {
  return new NotFoundException({
    code: 'MEMBER_NOT_FOUND',
    message: '成员不存在',
  });
}
