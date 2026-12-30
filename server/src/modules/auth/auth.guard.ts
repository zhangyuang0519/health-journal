import {
  CanActivate,
  ExecutionContext,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { JwtService } from '@nestjs/jwt';
import type { Request } from 'express';
import { IS_PUBLIC_KEY } from '../../common/decorators/public.decorator.js';

export interface AuthUser {
  id: bigint;
}

/**
 * 全局 JWT 守卫：未标记 @Public() 的接口一律要求 Bearer accessToken。
 * 失败统一返回 401 AUTH_UNAUTHORIZED。
 */
@Injectable()
export class JwtAuthGuard implements CanActivate {
  constructor(
    private readonly reflector: Reflector,
    private readonly jwt: JwtService,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const isPublic = this.reflector.getAllAndOverride<boolean>(IS_PUBLIC_KEY, [
      context.getHandler(),
      context.getClass(),
    ]);
    if (isPublic) return true;

    const req = context
      .switchToHttp()
      .getRequest<Request & { user?: AuthUser }>();
    const header = req.headers.authorization;
    if (!header?.startsWith('Bearer ')) {
      throw new UnauthorizedException({
        code: 'AUTH_UNAUTHORIZED',
        message: '未登录或登录已过期',
      });
    }

    try {
      const payload = await this.jwt.verifyAsync<{ sub?: string }>(
        header.slice(7),
      );
      if (!payload.sub) throw new Error('missing sub');
      req.user = { id: BigInt(payload.sub) };
      return true;
    } catch {
      throw new UnauthorizedException({
        code: 'AUTH_UNAUTHORIZED',
        message: '未登录或登录已过期',
      });
    }
  }
}
