import { Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';

export const FAMILY_ROLE_OWNER = 1;
export const FAMILY_ROLE_MANAGER = 2;

export interface FamilyMembership {
  familyId: bigint;
  role: number;
}

@Injectable()
export class FamilyService {
  constructor(private readonly prisma: PrismaService) {}

  async findMembership(userId: bigint): Promise<FamilyMembership | null> {
    const row = await this.prisma.familyUser.findUnique({
      where: { userId },
      select: { familyId: true, role: true },
    });
    return row ? { familyId: row.familyId, role: row.role } : null;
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

  private async nicknameOf(userId: bigint): Promise<string | null> {
    const user = await this.prisma.user.findUnique({
      where: { id: userId },
      select: { nickname: true },
    });
    return user?.nickname ?? null;
  }
}

function isUniqueConstraintError(error: unknown): boolean {
  return (
    typeof error === 'object' &&
    error !== null &&
    (error as { code?: unknown }).code === 'P2002'
  );
}
