import {
  ForbiddenException,
  NotFoundException,
  type ArgumentsHost,
  type ExecutionContext,
} from '@nestjs/common';
import type { FamilyService } from '../../modules/family/family.service.js';
import type { PrismaService } from '../../modules/prisma/prisma.service.js';
import {
  FamilyAccessGuard,
  type RequestWithFamily,
} from './family-access.guard.js';

function makeContext(req: Partial<RequestWithFamily>): ExecutionContext {
  const host = {
    switchToHttp: () => ({ getRequest: () => req }),
  } as unknown as ArgumentsHost;
  return {
    switchToHttp: () => host.switchToHttp(),
  } as unknown as ExecutionContext;
}

function makeGuard() {
  const family = { ensureFamilyForUser: vi.fn() };
  const prisma = { member: { findUnique: vi.fn() } };
  const guard = new FamilyAccessGuard(
    family as unknown as FamilyService,
    prisma as unknown as PrismaService,
  );
  return { family, prisma, guard };
}

describe('FamilyAccessGuard', () => {
  it('请求未带用户时拒绝（403）', async () => {
    const { guard } = makeGuard();
    await expect(guard.canActivate(makeContext({}))).rejects.toThrow(
      ForbiddenException,
    );
  });

  it('列表/新建接口（无 :id）只挂当前家庭，不查成员', async () => {
    const { guard, family, prisma } = makeGuard();
    family.ensureFamilyForUser.mockResolvedValue({ familyId: 10n, role: 1 });
    const req: Partial<RequestWithFamily> = { user: { id: 1n } };

    await expect(guard.canActivate(makeContext(req))).resolves.toBe(true);
    expect(req.family).toEqual({ familyId: 10n, role: 1 });
    expect(prisma.member.findUnique).not.toHaveBeenCalled();
  });

  it(':id 非数字时返回 404 MEMBER_NOT_FOUND', async () => {
    const { guard, family, prisma } = makeGuard();
    family.ensureFamilyForUser.mockResolvedValue({ familyId: 10n, role: 1 });
    const req = {
      user: { id: 1n },
      params: { id: 'abc' },
    } as unknown as Partial<RequestWithFamily>;

    await expect(guard.canActivate(makeContext(req))).rejects.toThrow(
      NotFoundException,
    );
    expect(prisma.member.findUnique).not.toHaveBeenCalled();
  });

  it('成员不存在或已软删时返回 404', async () => {
    const { guard, family, prisma } = makeGuard();
    family.ensureFamilyForUser.mockResolvedValue({ familyId: 10n, role: 1 });
    prisma.member.findUnique.mockResolvedValue({
      id: 3n,
      familyId: 10n,
      deletedAt: new Date(),
    });
    const req = {
      user: { id: 1n },
      params: { id: '3' },
    } as unknown as Partial<RequestWithFamily>;

    await expect(guard.canActivate(makeContext(req))).rejects.toThrow(
      NotFoundException,
    );
  });

  it('成员属于其他家庭时返回 403 FAMILY_FORBIDDEN', async () => {
    const { guard, family, prisma } = makeGuard();
    family.ensureFamilyForUser.mockResolvedValue({ familyId: 10n, role: 1 });
    prisma.member.findUnique.mockResolvedValue({
      id: 3n,
      familyId: 99n,
      deletedAt: null,
    });
    const req = {
      user: { id: 1n },
      params: { id: '3' },
    } as unknown as Partial<RequestWithFamily>;

    let caught: ForbiddenException | undefined;
    try {
      await guard.canActivate(makeContext(req));
    } catch (error) {
      caught = error as ForbiddenException;
    }
    expect(caught).toBeInstanceOf(ForbiddenException);
    expect(caught?.getResponse()).toMatchObject({ code: 'FAMILY_FORBIDDEN' });
  });

  it('成员属于当前家庭时放行并挂上 familyMember', async () => {
    const { guard, family, prisma } = makeGuard();
    family.ensureFamilyForUser.mockResolvedValue({ familyId: 10n, role: 1 });
    prisma.member.findUnique.mockResolvedValue({
      id: 3n,
      familyId: 10n,
      deletedAt: null,
    });
    const req = {
      user: { id: 1n },
      params: { id: '3' },
    } as unknown as Partial<RequestWithFamily>;

    await expect(guard.canActivate(makeContext(req))).resolves.toBe(true);
    expect(req.familyMember).toEqual({ id: 3n, familyId: 10n });
  });
});
