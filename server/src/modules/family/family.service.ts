import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  HttpException,
  HttpStatus,
  Injectable,
  NotFoundException,
  Optional,
} from '@nestjs/common';
import { randomInt } from 'node:crypto';
import { Prisma } from '../../generated/prisma/client.js';
import { CryptoService } from '../../common/crypto/crypto.service.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { RedisService } from '../redis/redis.service.js';

export const FAMILY_ROLE_OWNER = 1;
export const FAMILY_ROLE_MANAGER = 2;
export const FAMILY_MAX_USERS = 5;
export const FAMILY_MAX_MEMBERS = 8;
export const INVITE_CODE_TTL_MS = 7 * 24 * 60 * 60 * 1000;
export const DISSOLVE_COOLDOWN_MS = 7 * 24 * 60 * 60 * 1000;
export const JOIN_RATE_LIMIT_PER_USER = 10;
export const JOIN_RATE_LIMIT_PER_IP = 100;
export const JOIN_RATE_WINDOW_SECONDS = 10 * 60;

export interface FamilyMembership {
  familyId: bigint;
  role: number;
}

export interface FamilyAudit {
  userId: bigint;
  ip?: string | null;
  ua?: string | null;
}

export interface PublicFamily {
  id: string;
  name: string;
  myRole: number;
  inviteCode: string | null;
  inviteCodeExpiresAt: string | null;
  dissolveRequestedAt: string | null;
  dissolveScheduledAt: string | null;
  userCount: number;
  memberCount: number;
  maxUsers: number;
  maxMembers: number;
  createdAt: string;
}

export interface PublicFamilyUser {
  userId: string;
  nickname: string | null;
  phoneMasked: string | null;
  role: number;
  isSelf: boolean;
  joinedAt: string;
}

export interface InviteCodeResult {
  inviteCode: string;
  inviteCodeExpiresAt: string;
}

export interface DissolveRequestResult {
  dissolveRequestedAt: string;
  dissolveScheduledAt: string;
}

@Injectable()
export class FamilyService {
  constructor(
    private readonly prisma: PrismaService,
    @Optional() private readonly redis?: RedisService,
    @Optional() private readonly crypto?: CryptoService,
  ) {}

  /**
   * 查询账号所属家庭；家庭解散冷静期到期时先完成惰性收尾（软删除数据并移除家庭账号），
   * 返回 null 后由 ensureFamilyForUser 自动为账号新建个人家庭。
   */
  async findMembership(userId: bigint): Promise<FamilyMembership | null> {
    const row = await this.prisma.familyUser.findUnique({
      where: { userId },
      select: {
        familyId: true,
        role: true,
        family: {
          select: { deletedAt: true, dissolveRequestedAt: true },
        },
      },
    });
    if (!row) return null;
    const family = (row as { family?: { deletedAt?: Date | null; dissolveRequestedAt?: Date | null } })
      .family;
    if (family?.deletedAt) return null;
    if (family?.dissolveRequestedAt && this.isDissolveDue(family.dissolveRequestedAt)) {
      await this.finalizeDissolvedFamily(row.familyId);
      return null;
    }
    return { familyId: row.familyId, role: row.role };
  }

  /**
   * 注册时自动创建家庭（自己为所有者），家庭名默认「XX的家」。
   * MVP 一人一家；已有家庭的账号直接返回，兼容该功能上线前创建的老账号。
   */
  async ensureFamilyForUser(
    userId: bigint,
    nickname?: string | null,
  ): Promise<FamilyMembership> {
    const existing = await this.findMembership(userId);
    if (existing) return existing;

    const baseName =
      nickname?.trim() || (await this.nicknameOf(userId)) || '我';
    try {
      return await this.prisma.$transaction(async (tx) => {
        const family = await tx.family.create({
          data: {
            name: `${baseName}的家`,
            ownerUserId: userId,
          },
        });
        const membership = await tx.familyUser.create({
          data: {
            familyId: family.id,
            userId,
            role: FAMILY_ROLE_OWNER,
          },
        });
        return { familyId: membership.familyId, role: membership.role };
      });
    } catch (error) {
      // 并发首次登录可能同时创建，撞 family_users.UNIQUE(user_id) 时重查一次
      if (isUniqueConstraintError(error)) {
        const membership = await this.findMembership(userId);
        if (membership) return membership;
      }
      throw error;
    }
  }

  async getCurrent(
    familyId: bigint,
    userId: bigint,
  ): Promise<PublicFamily> {
    const membership = await this.membershipOf(familyId, userId);
    const [family, userCount, memberCount] = await Promise.all([
      this.prisma.family.findUnique({ where: { id: familyId } }),
      this.prisma.familyUser.count({ where: { familyId } }),
      this.prisma.member.count({ where: { familyId, deletedAt: null } }),
    ]);
    if (!family || family.deletedAt) {
      throw new NotFoundException({
        code: 'FAMILY_NOT_FOUND',
        message: '家庭不存在',
      });
    }
    const inviteCode = family.inviteCode;
    const inviteExpiresAt = family.inviteCodeExpiresAt;
    const activeInvite =
      inviteCode !== null &&
      inviteExpiresAt !== null &&
      inviteExpiresAt.getTime() > Date.now();
    return {
      id: family.id.toString(),
      name: family.name,
      myRole: membership.role,
      inviteCode: activeInvite ? inviteCode : null,
      inviteCodeExpiresAt:
        activeInvite && inviteExpiresAt
          ? inviteExpiresAt.toISOString()
          : null,
      dissolveRequestedAt: family.dissolveRequestedAt
        ? family.dissolveRequestedAt.toISOString()
        : null,
      dissolveScheduledAt: family.dissolveRequestedAt
        ? new Date(
            family.dissolveRequestedAt.getTime() + DISSOLVE_COOLDOWN_MS,
          ).toISOString()
        : null,
      userCount,
      memberCount,
      maxUsers: FAMILY_MAX_USERS,
      maxMembers: FAMILY_MAX_MEMBERS,
      createdAt: family.createdAt.toISOString(),
    };
  }

  /** 生成/重置 6 位数字邀请码，7 天有效；所有者与管理者均可操作 */
  async generateInviteCode(
    familyId: bigint,
    audit: FamilyAudit,
  ): Promise<InviteCodeResult> {
    const expiresAt = new Date(Date.now() + INVITE_CODE_TTL_MS);
    for (let attempt = 0; attempt < 5; attempt += 1) {
      const code = randomInt(0, 1_000_000).toString().padStart(6, '0');
      try {
        await this.prisma.$transaction(async (tx) => {
          await tx.family.update({
            where: { id: familyId },
            data: { inviteCode: code, inviteCodeExpiresAt: expiresAt },
          });
          await tx.auditLog.create({
            data: {
              userId: audit.userId,
              action: 'family.invite_code_generate',
              targetType: 'family',
              targetId: familyId,
              ip: audit.ip ?? null,
              ua: audit.ua ?? null,
            },
          });
        });
        return {
          inviteCode: code,
          inviteCodeExpiresAt: expiresAt.toISOString(),
        };
      } catch (error) {
        if (!isUniqueConstraintError(error)) throw error;
      }
    }
    throw new ConflictException({
      code: 'FAMILY_INVITE_CODE_GENERATE_FAILED',
      message: '邀请码生成失败，请重试',
    });
  }

  async listUsers(
    familyId: bigint,
    currentUserId: bigint,
  ): Promise<PublicFamilyUser[]> {
    const rows = await this.prisma.familyUser.findMany({
      where: { familyId },
      orderBy: [{ role: 'asc' }, { joinedAt: 'asc' }, { id: 'asc' }],
      include: {
        user: { select: { id: true, nickname: true, phoneEnc: true } },
      },
    });
    return rows.map((row) => ({
      userId: row.userId.toString(),
      nickname: row.user.nickname,
      phoneMasked: this.maskPhone(row.user.phoneEnc),
      role: row.role,
      isSelf: row.userId === currentUserId,
      joinedAt: row.joinedAt.toISOString(),
    }));
  }

  /**
   * 凭邀请码加入其他家庭：
   * - 邀请码 6 位数字、7 天有效、可按账号与 IP 限流
   * - 现家庭只有自己且无健康成员时自动软删旧家庭并加入；否则提示先处理
   * - 目标家庭最多 5 个账号；加入后角色为管理者
   */
  async joinByInviteCode(
    userId: bigint,
    rawCode: string,
    audit: Omit<FamilyAudit, 'userId'>,
  ): Promise<PublicFamily> {
    await this.assertJoinRateLimit(userId, audit.ip);

    const code = rawCode.trim();
    if (!/^\d{6}$/.test(code)) {
      throw inviteInvalid();
    }
    const target = await this.prisma.family.findUnique({
      where: { inviteCode: code },
    });
    if (
      !target ||
      target.deletedAt ||
      !target.inviteCodeExpiresAt ||
      target.inviteCodeExpiresAt.getTime() <= Date.now()
    ) {
      throw inviteInvalid();
    }

    const current = await this.ensureFamilyForUser(userId);
    if (current.familyId === target.id) {
      throw new ConflictException({
        code: 'FAMILY_ALREADY_MEMBER',
        message: '你已经在这个家庭中了',
      });
    }

    const [targetUserCount, currentUserCount, currentMemberCount] =
      await Promise.all([
        this.prisma.familyUser.count({ where: { familyId: target.id } }),
        this.prisma.familyUser.count({ where: { familyId: current.familyId } }),
        this.prisma.member.count({
          where: { familyId: current.familyId, deletedAt: null },
        }),
      ]);
    if (targetUserCount >= FAMILY_MAX_USERS) {
      throw new ConflictException({
        code: 'FAMILY_USER_LIMIT_EXCEEDED',
        message: '该家庭账号数量已达上限',
      });
    }
    if (currentMemberCount > 0 || currentUserCount > 1) {
      throw new ConflictException({
        code: 'FAMILY_HAS_MEMBERS',
        message: '当前家庭已有健康成员或其他账号，无法直接加入其他家庭',
      });
    }

    await this.prisma.$transaction(async (tx) => {
      await tx.familyUser.delete({ where: { userId } });
      await tx.family.update({
        where: { id: current.familyId },
        data: { deletedAt: new Date(), inviteCode: null, inviteCodeExpiresAt: null },
      });
      await tx.familyUser.create({
        data: {
          familyId: target.id,
          userId,
          role: FAMILY_ROLE_MANAGER,
        },
      });
      await tx.user.update({
        where: { id: userId },
        data: { currentMemberId: null },
      });
      await tx.auditLog.create({
        data: {
          userId,
          action: 'family.join',
          targetType: 'family',
          targetId: target.id,
          ip: audit.ip ?? null,
          ua: audit.ua ?? null,
        },
      });
    });

    return this.getCurrent(target.id, userId);
  }

  async removeUser(
    familyId: bigint,
    actorRole: number,
    actorUserId: bigint,
    targetUserId: bigint,
    audit: Omit<FamilyAudit, 'userId'>,
  ): Promise<{ removed: true }> {
    await this.assertOwner(actorRole);
    const target = await this.prisma.familyUser.findUnique({
      where: { userId: targetUserId },
    });
    if (!target || target.familyId !== familyId) {
      throw new NotFoundException({
        code: 'FAMILY_USER_NOT_FOUND',
        message: '家庭账号不存在',
      });
    }
    if (target.role === FAMILY_ROLE_OWNER || targetUserId === actorUserId) {
      throw new BadRequestException({
        code: 'FAMILY_CANNOT_REMOVE_OWNER',
        message: '不能移除所有者，请先转让所有者',
      });
    }
    await this.prisma.$transaction(async (tx) => {
      await tx.familyUser.delete({ where: { userId: targetUserId } });
      await tx.user.update({
        where: { id: targetUserId },
        data: { currentMemberId: null },
      });
      await tx.auditLog.create({
        data: {
          userId: actorUserId,
          action: 'family.remove_user',
          targetType: 'user',
          targetId: targetUserId,
          ip: audit.ip ?? null,
          ua: audit.ua ?? null,
        },
      });
    });
    return { removed: true };
  }

  async transferOwner(
    familyId: bigint,
    actorRole: number,
    actorUserId: bigint,
    targetUserId: bigint,
    audit: Omit<FamilyAudit, 'userId'>,
  ): Promise<{ ownerUserId: string }> {
    await this.assertOwner(actorRole);
    if (targetUserId === actorUserId) {
      throw new BadRequestException({
        code: 'FAMILY_TRANSFER_INVALID',
        message: '不能转让给自己',
      });
    }
    const target = await this.prisma.familyUser.findUnique({
      where: { userId: targetUserId },
    });
    if (!target || target.familyId !== familyId) {
      throw new NotFoundException({
        code: 'FAMILY_USER_NOT_FOUND',
        message: '家庭账号不存在',
      });
    }
    await this.prisma.$transaction(async (tx) => {
      await tx.familyUser.update({
        where: { userId: actorUserId },
        data: { role: FAMILY_ROLE_MANAGER },
      });
      await tx.familyUser.update({
        where: { userId: targetUserId },
        data: { role: FAMILY_ROLE_OWNER },
      });
      await tx.family.update({
        where: { id: familyId },
        data: { ownerUserId: targetUserId },
      });
      await tx.auditLog.create({
        data: {
          userId: actorUserId,
          action: 'family.transfer_owner',
          targetType: 'user',
          targetId: targetUserId,
          ip: audit.ip ?? null,
          ua: audit.ua ?? null,
        },
      });
    });
    return { ownerUserId: targetUserId.toString() };
  }

  /** 发起解散（仅所有者）：进入 7 天冷静期，期间可取消；到期后由后续请求惰性收尾 */
  async requestDissolve(
    familyId: bigint,
    actorRole: number,
    actorUserId: bigint,
    audit: Omit<FamilyAudit, 'userId'>,
  ): Promise<DissolveRequestResult> {
    await this.assertOwner(actorRole);
    const family = await this.prisma.family.findUnique({
      where: { id: familyId },
    });
    if (!family || family.deletedAt) {
      throw new NotFoundException({
        code: 'FAMILY_NOT_FOUND',
        message: '家庭不存在',
      });
    }
    const requestedAt = family.dissolveRequestedAt ?? new Date();
    if (!family.dissolveRequestedAt) {
      await this.prisma.$transaction(async (tx) => {
        await tx.family.update({
          where: { id: familyId },
          data: {
            dissolveRequestedAt: requestedAt,
            inviteCode: null,
            inviteCodeExpiresAt: null,
          },
        });
        await tx.auditLog.create({
          data: {
            userId: actorUserId,
            action: 'family.dissolve_request',
            targetType: 'family',
            targetId: familyId,
            ip: audit.ip ?? null,
            ua: audit.ua ?? null,
          },
        });
      });
    }
    return {
      dissolveRequestedAt: requestedAt.toISOString(),
      dissolveScheduledAt: new Date(
        requestedAt.getTime() + DISSOLVE_COOLDOWN_MS,
      ).toISOString(),
    };
  }

  async cancelDissolve(
    familyId: bigint,
    actorRole: number,
    actorUserId: bigint,
    audit: Omit<FamilyAudit, 'userId'>,
  ): Promise<{ cancelled: boolean }> {
    await this.assertOwner(actorRole);
    return this.prisma.$transaction(async (tx) => {
      const result = await tx.family.updateMany({
        where: { id: familyId, dissolveRequestedAt: { not: null } },
        data: { dissolveRequestedAt: null },
      });
      if (result.count === 0) return { cancelled: false };
      await tx.auditLog.create({
        data: {
          userId: actorUserId,
          action: 'family.dissolve_cancel',
          targetType: 'family',
          targetId: familyId,
          ip: audit.ip ?? null,
          ua: audit.ua ?? null,
        },
      });
      return { cancelled: true };
    });
  }

  /** 解散冷静期到期收尾：软删除家庭及全部业务数据，移除家庭账号关系，写审计 */
  async finalizeDissolvedFamily(familyId: bigint): Promise<boolean> {
    return this.prisma.$transaction(async (tx) => {
      const family = await tx.family.findUnique({ where: { id: familyId } });
      if (!family || family.deletedAt) return false;
      if (!family.dissolveRequestedAt || !this.isDissolveDue(family.dissolveRequestedAt)) {
        return false;
      }
      const now = new Date();
      const members = await tx.member.findMany({
        where: { familyId },
        select: { id: true },
      });
      const memberIds = members.map((member) => member.id);
      if (memberIds.length > 0) {
        await tx.memberHealthItem.updateMany({
          where: { memberId: { in: memberIds }, deletedAt: null },
          data: { deletedAt: now },
        });
        await tx.record.updateMany({
          where: { memberId: { in: memberIds }, deletedAt: null },
          data: { deletedAt: now },
        });
        await tx.conversation.updateMany({
          where: { memberId: { in: memberIds }, deletedAt: null },
          data: { deletedAt: now },
        });
        await tx.member.updateMany({
          where: { familyId, deletedAt: null },
          data: { deletedAt: now },
        });
      }
      const familyUsers = await tx.familyUser.findMany({
        where: { familyId },
        select: { userId: true },
      });
      const userIds = familyUsers.map((row) => row.userId);
      if (userIds.length > 0) {
        await tx.user.updateMany({
          where: { id: { in: userIds }, currentMemberId: { not: null } },
          data: { currentMemberId: null },
        });
        await tx.familyUser.deleteMany({ where: { familyId } });
      }
      await tx.family.update({
        where: { id: familyId },
        data: {
          deletedAt: now,
          inviteCode: null,
          inviteCodeExpiresAt: null,
          dissolveRequestedAt: null,
        },
      });
      await tx.auditLog.create({
        data: {
          userId: family.ownerUserId,
          action: 'family.dissolve_completed',
          targetType: 'family',
          targetId: familyId,
        },
      });
      return true;
    });
  }

  private isDissolveDue(requestedAt: Date): boolean {
    return Date.now() - requestedAt.getTime() >= DISSOLVE_COOLDOWN_MS;
  }

  private async assertOwner(role: number): Promise<void> {
    if (role !== FAMILY_ROLE_OWNER) {
      throw new ForbiddenException({
        code: 'FAMILY_OWNER_REQUIRED',
        message: '仅家庭所有者可执行此操作',
      });
    }
  }

  private async membershipOf(
    familyId: bigint,
    userId: bigint,
  ): Promise<FamilyMembership> {
    const membership = await this.findMembership(userId);
    if (!membership || membership.familyId !== familyId) {
      throw new ForbiddenException({
        code: 'FAMILY_FORBIDDEN',
        message: '无权访问该家庭',
      });
    }
    return membership;
  }

  private async assertJoinRateLimit(
    userId: bigint,
    ip?: string | null,
  ): Promise<void> {
    if (!this.redis) return;
    try {
      const { client } = this.redis;
      const checks: Array<[string, number, number]> = [
        [`family:join:user:${userId.toString()}`, JOIN_RATE_LIMIT_PER_USER, 1],
      ];
      if (ip) {
        checks.push([`family:join:ip:${ip}`, JOIN_RATE_LIMIT_PER_IP, 1]);
      }
      for (const [key, limit, amount] of checks) {
        const count = await client.incrby(key, amount);
        if (count === amount) {
          await client.expire(key, JOIN_RATE_WINDOW_SECONDS);
        }
        if (count > limit) {
          throw new HttpException(
            {
              code: 'FAMILY_JOIN_RATE_LIMITED',
              message: '尝试次数过多，请稍后再试',
            },
            HttpStatus.TOO_MANY_REQUESTS,
          );
        }
      }
    } catch (error) {
      if (error instanceof HttpException) throw error;
      // Redis 异常时不阻塞正常的加入流程
    }
  }

  private maskPhone(phoneEnc: string): string | null {
    if (!this.crypto) return null;
    try {
      const phone = this.crypto.decrypt(phoneEnc);
      if (phone.length < 7) return '***';
      return `${phone.slice(0, 3)}****${phone.slice(-4)}`;
    } catch {
      return null;
    }
  }

  private async nicknameOf(userId: bigint): Promise<string | null> {
    const user = await this.prisma.user.findUnique({
      where: { id: userId },
      select: { nickname: true },
    });
    return user?.nickname ?? null;
  }
}

function inviteInvalid(): BadRequestException {
  return new BadRequestException({
    code: 'FAMILY_INVITE_INVALID',
    message: '邀请码无效或已过期',
  });
}

function isUniqueConstraintError(error: unknown): boolean {
  return (
    error instanceof Prisma.PrismaClientKnownRequestError
      ? error.code === 'P2002'
      : typeof error === 'object' &&
        error !== null &&
        (error as { code?: unknown }).code === 'P2002'
  );
}
