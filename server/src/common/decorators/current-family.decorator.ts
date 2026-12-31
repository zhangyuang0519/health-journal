import { createParamDecorator, ExecutionContext } from '@nestjs/common';
import type { FamilyMembership } from '../../modules/family/family.service.js';

/** 取出 FamilyAccessGuard 校验后挂到请求上的当前家庭与角色 */
export const CurrentFamily = createParamDecorator(
  (_data: unknown, ctx: ExecutionContext): FamilyMembership => {
    const req = ctx.switchToHttp().getRequest<{ family?: FamilyMembership }>();
    if (!req.family) {
      throw new Error('CurrentFamily 需与 FamilyAccessGuard 一起使用');
    }
    return req.family;
  },
);
