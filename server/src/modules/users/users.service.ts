import {
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import type { User } from '../../generated/prisma/client.js';
import { CryptoService } from '../../common/crypto/crypto.service.js';
import { FamilyService } from '../family/family.service.js';
import { PrismaService } from '../prisma/prisma.service.js';

export interface PublicUser {
  id: string;
  nickname: string | null;
  avatarUrl: string | null;
  currentMemberId: string | null;
  createdAt: string;
}

@Injectable()
export class UsersService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly crypto: CryptoService,
    private readonly family: FamilyService,
  ) {}

  phoneHash(phone: string): string {
    return this.crypto.hmac(`phone:${phone}`);
  }

  /**
   * 按手机号查找用户；不存在则创建（手机号验证码验证通过即注册）。
   * 注册时自动创建家庭（设计文档 3.2.1）；老账号每次登录也确保已有家庭。
   */
  async findOrCreateByPhone(
    phone: string,
  ): Promise<{ user: User; isNew: boolean }> {
    const hash = this.phoneHash(phone);
    const existing = await this.prisma.user.findUnique({
      where: { phoneHash: hash },
    });
    if (existing) {
      await this.family.ensureFamilyForUser(existing.id, existing.nickname);
      return { user: existing, isNew: false };
    }

    const user = await this.prisma.user.create({
      data: {
        phoneEnc: this.crypto.encrypt(phone),
        phoneHash: hash,
        nickname: `用户${phone.slice(-4)}`,
      },
    });
    await this.family.ensureFamilyForUser(user.id, user.nickname);
    return { user, isNew: true };
  }

  async findById(id: bigint): Promise<User | null> {
    return this.prisma.user.findUnique({ where: { id } });
  }

  /** 切换当前成员：成员必须属于当前账号所在家庭且未删除 */
  async setCurrentMember(
    userId: bigint,
    memberId: bigint,
  ): Promise<{ currentMemberId: string }> {
    const membership = await this.family.ensureFamilyForUser(userId);
    const member = await this.prisma.member.findUnique({
      where: { id: memberId },
      select: { id: true, familyId: true, deletedAt: true },
    });
    if (!member || member.deletedAt) {
      throw new NotFoundException({
        code: 'MEMBER_NOT_FOUND',
        message: '成员不存在',
      });
    }
    if (member.familyId !== membership.familyId) {
      throw new ForbiddenException({
        code: 'FAMILY_FORBIDDEN',
        message: '无权使用该成员',
      });
    }

    await this.prisma.user.update({
      where: { id: userId },
      data: { currentMemberId: memberId },
    });
    return { currentMemberId: memberId.toString() };
  }

  toPublic(user: User): PublicUser {
    return {
      id: user.id.toString(),
      nickname: user.nickname,
      avatarUrl: user.avatarUrl,
      currentMemberId: user.currentMemberId
        ? user.currentMemberId.toString()
        : null,
      createdAt: user.createdAt.toISOString(),
    };
  }
}
