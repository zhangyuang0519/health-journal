import { Injectable, UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { JwtService } from '@nestjs/jwt';
import { createHash, randomBytes } from 'node:crypto';
import { RedisService } from '../redis/redis.service.js';

export interface TokenPair {
  accessToken: string;
  refreshToken: string;
  tokenType: 'Bearer';
  expiresIn: number;
}

/**
 * 令牌策略(设计文档 3.1):
 * - accessToken: JWT,短期
 * - refreshToken: 随机不透明串,存 Redis(只存哈希)可撤销,刷新时轮换(rotation)
 */
@Injectable()
export class TokenService {
  private readonly accessTtl: number;
  private readonly refreshTtl: number;

  constructor(
    private readonly jwt: JwtService,
    config: ConfigService,
    private readonly redis: RedisService,
  ) {
    this.accessTtl = Number(config.get<string>('ACCESS_TOKEN_TTL_SECONDS') ?? 7200);
    this.refreshTtl = Number(config.get<string>('REFRESH_TOKEN_TTL_SECONDS') ?? 2592000);
  }

  async issue(userId: bigint): Promise<TokenPair> {
    const accessToken = await this.jwt.signAsync({ sub: userId.toString() });
    const refreshToken = randomBytes(32).toString('base64url');
    await this.redis.client.set(
      this.refreshKey(refreshToken),
      userId.toString(),
      'EX',
      this.refreshTtl,
    );
    return {
      accessToken,
      refreshToken,
      tokenType: 'Bearer',
      expiresIn: this.accessTtl,
    };
  }

  /** 刷新令牌轮换:旧 refreshToken 立即作废,签发新的一对令牌 */
  async rotate(refreshToken: string): Promise<TokenPair> {
    const key = this.refreshKey(refreshToken);
    const userId = await this.redis.client.get(key);
    if (!userId) {
      throw new UnauthorizedException({
        code: 'AUTH_REFRESH_INVALID',
        message: '登录已失效,请重新登录',
      });
    }
    await this.redis.client.del(key);
    return this.issue(BigInt(userId));
  }

  async revoke(refreshToken: string): Promise<void> {
    await this.redis.client.del(this.refreshKey(refreshToken));
  }

  private refreshKey(token: string): string {
    const hash = createHash('sha256').update(token).digest('hex');
    return `auth:rt:${hash}`;
  }
}
