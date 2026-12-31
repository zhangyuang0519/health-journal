import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import type { Request } from 'express';
import type { AuthUser } from '../decorators/current-user.decorator.js';
import {
  FamilyService,
  type FamilyMembership,
} from '../../modules/family/family.service.js';
import { PrismaService } from '../../modules/prisma/prisma.service.js';

export interface RequestWithFamily extends Request {
  user?: AuthUser;
  family?: FamilyMembership;
  familyMember?: { id: bigint; familyId: bigint };
}

/**
 * 家庭归属校验守卫（设计文档 4.3 / 5.3）：
 * - 解析当前账号所属家庭并挂到 req.family（老账号无家庭时自动补建）
 * - 路由带 :id 时视为成员 id：不存在/已删除 → 404；属于其他家庭 → 403
 * 后续记录、会话等带 member_id 的接口复用同一归属校验思路。
 */
@Injectable()
export class FamilyAccessGuard implements CanActivate {
  constructor(
    private readonly family: FamilyService,
    private readonly prisma: PrismaService,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const req = context.switchToHttp().getRequest<RequestWithFamily>();
    if (!req.user) {
      throw new ForbiddenException({
        code: 'FAMILY_FORBIDDEN',
        message: '无权访问该家庭数据',
      });
    }

    const membership = await this.family.ensureFamilyForUser(req.user.id);
    req.family = membership;

    const rawId = (req.params as Record<string, unknown> | undefined)?.id;
    if (rawId === undefined) {
      return true;
    }

    const memberId =
      typeof rawId === 'string' && /^\d+$/.test(rawId) ? BigInt(rawId) : null;
    if (memberId === null) {
      throw new NotFoundException({
        code: 'MEMBER_NOT_FOUND',
        message: '成员不存在',
      });
    }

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
        message: '无权访问该成员',
      });
    }
    req.familyMember = { id: member.id, familyId: member.familyId };
    return true;
  }
}
