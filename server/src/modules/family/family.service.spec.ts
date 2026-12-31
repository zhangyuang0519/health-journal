import type { PrismaService } from '../prisma/prisma.service.js';
import { FamilyService, FAMILY_ROLE_OWNER } from './family.service.js';

function makePrisma() {
  const prisma = {
    familyUser: { findUnique: vi.fn(), create: vi.fn() },
    family: { create: vi.fn() },
    user: { findUnique: vi.fn() },
    $transaction: vi.fn(async (fn: (tx: typeof prisma) => unknown) =>
      fn(prisma),
    ),
  };
  return prisma;
}

describe('FamilyService', () => {
  it('已有家庭的账号直接返回，不再建家庭', async () => {
    const prisma = makePrisma();
    const service = new FamilyService(prisma as unknown as PrismaService);
    prisma.familyUser.findUnique.mockResolvedValue({
      familyId: 5n,
      role: 2,
    });

    const result = await service.ensureFamilyForUser(1n, '用户8000');

    expect(result).toEqual({ familyId: 5n, role: 2 });
    expect(prisma.$transaction).not.toHaveBeenCalled();
  });

  it('新账号创建家庭「XX的家」并设为所有者', async () => {
    const prisma = makePrisma();
    const service = new FamilyService(prisma as unknown as PrismaService);
    prisma.familyUser.findUnique.mockResolvedValue(null);
    prisma.family.create.mockResolvedValue({ id: 7n });
    prisma.familyUser.create.mockResolvedValue({
      familyId: 7n,
      role: FAMILY_ROLE_OWNER,
    });

    const result = await service.ensureFamilyForUser(1n, '用户8000');

    expect(prisma.family.create).toHaveBeenCalledWith({
      data: { name: '用户8000的家', ownerUserId: 1n },
    });
    expect(prisma.familyUser.create).toHaveBeenCalledWith({
      data: { familyId: 7n, userId: 1n, role: FAMILY_ROLE_OWNER },
    });
    expect(result).toEqual({ familyId: 7n, role: FAMILY_ROLE_OWNER });
  });

  it('未传昵称时回查用户昵称，仍为空则用「我」', async () => {
    const prisma = makePrisma();
    const service = new FamilyService(prisma as unknown as PrismaService);
    prisma.familyUser.findUnique.mockResolvedValue(null);
    prisma.user.findUnique.mockResolvedValue({ nickname: null });
    prisma.family.create.mockResolvedValue({ id: 7n });
    prisma.familyUser.create.mockResolvedValue({
      familyId: 7n,
      role: FAMILY_ROLE_OWNER,
    });

    await service.ensureFamilyForUser(1n);

    expect(prisma.family.create).toHaveBeenCalledWith({
      data: { name: '我的家', ownerUserId: 1n },
    });
  });

  it('并发创建撞唯一约束时重查并返回已有家庭', async () => {
    const prisma = makePrisma();
    const service = new FamilyService(prisma as unknown as PrismaService);
    prisma.familyUser.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({ familyId: 8n, role: 1 });
    prisma.$transaction.mockRejectedValue({ code: 'P2002' });

    const result = await service.ensureFamilyForUser(1n, '用户8000');

    expect(result).toEqual({ familyId: 8n, role: 1 });
  });
});
