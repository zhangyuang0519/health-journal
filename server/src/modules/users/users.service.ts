import { Injectable } from '@nestjs/common';
import type { User } from '../../generated/prisma/client.js';
import { CryptoService } from '../../common/crypto/crypto.service.js';
import { PrismaService } from '../prisma/prisma.service.js';

export interface PublicUser {
  id: string;
  nickname: string | null;
  avatarUrl: string | null;
  createdAt: string;
}

@Injectable()
export class UsersService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly crypto: CryptoService,
  ) {}

  phoneHash(phone: string): string {
    return this.crypto.hmac(`phone:${phone}`);
  }

  /** 按手机号查找用户；不存在则创建（手机号验证码验证通过即注册） */
  async findOrCreateByPhone(
    phone: string,
  ): Promise<{ user: User; isNew: boolean }> {
    const hash = this.phoneHash(phone);
    const existing = await this.prisma.user.findUnique({
      where: { phoneHash: hash },
    });
    if (existing) return { user: existing, isNew: false };

    const user = await this.prisma.user.create({
      data: {
        phoneEnc: this.crypto.encrypt(phone),
        phoneHash: hash,
        nickname: `用户${phone.slice(-4)}`,
      },
    });
    return { user, isNew: true };
  }

  async findById(id: bigint): Promise<User | null> {
    return this.prisma.user.findUnique({ where: { id } });
  }

  toPublic(user: User): PublicUser {
    return {
      id: user.id.toString(),
      nickname: user.nickname,
      avatarUrl: user.avatarUrl,
      createdAt: user.createdAt.toISOString(),
    };
  }
}
