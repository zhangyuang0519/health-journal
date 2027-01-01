import {
  BadRequestException,
  ForbiddenException,
  NotFoundException,
} from '@nestjs/common';
import type { PrismaService } from '../prisma/prisma.service.js';
import type { RedisService } from '../redis/redis.service.js';
import {
  DISSOLVE_COOLDOWN_MS,
  FAMILY_ROLE_MANAGER,
  FAMILY_ROLE_OWNER,
  FamilyService,
  INVITE_CODE_TTL_MS,
} from './family.service.js';

const NOW = new Date('2027-01-01T00:00:00.000Z');

function makeFamily(overrides: Record<string, unknown> = {}) {
  return {
    id: 5n,
    name: '王奶奶的家',
    ownerUserId: 1n,
    inviteCode: null,
    inviteCodeExpiresAt: null,
    dissolveRequestedAt: null,
    createdAt: NOW,
    updatedAt: NOW,
    deletedAt: null,
    ...overrides,
  };
}

function makePrisma() {
  const prisma = {
    familyUser: {
      findUnique: vi.fn(),
      findMany: vi.fn(),
      count: vi.fn(),
      create: vi.fn(),
      update: vi.fn(),
      delete: vi.fn(),
      deleteMany: vi.fn(),
    },
    family: {
      findUnique: vi.fn(),
      create: vi.fn(),
      update: vi.fn(),
      updateMany: vi.fn(),
    },
    user: {
      findUnique: vi.fn(),
      update: vi.fn(),
      updateMany: vi.fn(),
    },
    member: { findMany: vi.fn(), count: vi.fn(), updateMany: vi.fn() },
    memberHealthItem: { updateMany: vi.fn() },
    record: { updateMany: vi.fn() },
    conversation: { updateMany: vi.fn() },
    auditLog: { create: vi.fn() },
    $transaction: vi.fn(async (fn: (tx: typeof prisma) => unknown) =>
      fn(prisma),
    ),
  };
  return prisma;
}

function makeRedis() {
  const counts = new Map<string, number>();
  const client = {
    incrby: vi.fn(async (key: string, by: number) => {
      const next = (counts.get(key) ?? 0) + by;
      counts.set(key, next);
      return next;
    }),
    expire: vi.fn(async () => 1),
  };
  return { counts, client };
}

function makeService() {
  const prisma = makePrisma();
  const redis = makeRedis();
  const service = new FamilyService(
    prisma as unknown as PrismaService,
    { client: redis.client } as unknown as RedisService,
  );
  return { prisma, redis, service };
}

describe('FamilyService', () => {
  it('已有家庭的账号直接返回，不再建家庭', async () => {
    const { prisma, service } = makeService();
    prisma.familyUser.findUnique.mockResolvedValue({
      familyId: 5n,
      role: 2,
      family: { deletedAt: null, dissolveRequestedAt: null },
    });

    const result = await service.ensureFamilyForUser(1n, '用户8000');

    expect(result).toEqual({ familyId: 5n, role: 2 });
    expect(prisma.$transaction).not.toHaveBeenCalled();
  });

  it('新账号创建家庭「XX的家」并设为所有者', async () => {
    const { prisma, service } = makeService();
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
    const { prisma, service } = makeService();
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
    const { prisma, service } = makeService();
    prisma.familyUser.findUnique
      .mockResolvedValueOnce(null)
      .mockResolvedValueOnce({ familyId: 8n, role: 1 });
    prisma.$transaction.mockRejectedValue({ code: 'P2002' });

    const result = await service.ensureFamilyForUser(1n, '用户8000');

    expect(result).toEqual({ familyId: 8n, role: 1 });
  });

  it('findMembership：解散冷静期到期时完成收尾并返回 null', async () => {
    const { prisma, service } = makeService();
    prisma.familyUser.findUnique.mockResolvedValue({
      familyId: 5n,
      role: FAMILY_ROLE_OWNER,
      family: {
        deletedAt: null,
        dissolveRequestedAt: new Date(Date.now() - DISSOLVE_COOLDOWN_MS - 1000),
      },
    });
    const finalize = vi
      .spyOn(service, 'finalizeDissolvedFamily')
      .mockResolvedValue(true);

    expect(await service.findMembership(1n)).toBeNull();
    expect(finalize).toHaveBeenCalledWith(5n);
  });

  it('getCurrent 返回家庭信息、有效邀请码与解散冷静期；过期邀请码不返回', async () => {
    const { prisma, service } = makeService();
    prisma.familyUser.findUnique.mockResolvedValue({
      familyId: 5n,
      role: FAMILY_ROLE_OWNER,
      family: { deletedAt: null, dissolveRequestedAt: null },
    });
    prisma.family.findUnique.mockResolvedValue(
      makeFamily({
        inviteCode: '123456',
        inviteCodeExpiresAt: new Date(Date.now() + 60_000),
        dissolveRequestedAt: new Date('2027-01-01T00:00:00.000Z'),
      }),
    );
    prisma.familyUser.count.mockResolvedValue(2);
    prisma.member.count.mockResolvedValue(3);

    const family = await service.getCurrent(5n, 1n);

    expect(family).toMatchObject({
      id: '5',
      name: '王奶奶的家',
      myRole: FAMILY_ROLE_OWNER,
      inviteCode: '123456',
      userCount: 2,
      memberCount: 3,
      maxUsers: 5,
      maxMembers: 8,
    });
    expect(family.dissolveScheduledAt).not.toBeNull();

    prisma.family.findUnique.mockResolvedValue(
      makeFamily({
        inviteCode: '123456',
        inviteCodeExpiresAt: new Date(Date.now() - 60_000),
      }),
    );
    const expired = await service.getCurrent(5n, 1n);
    expect(expired.inviteCode).toBeNull();
    expect(expired.inviteCodeExpiresAt).toBeNull();
  });

  it('generateInviteCode 生成 6 位数字码并写审计；撞码时重试', async () => {
    const { prisma, service } = makeService();
    prisma.family.update
      .mockRejectedValueOnce({ code: 'P2002' })
      .mockResolvedValue(makeFamily());

    const result = await service.generateInviteCode(5n, { userId: 1n });

    expect(result.inviteCode).toMatch(/^\d{6}$/);
    expect(prisma.family.update).toHaveBeenCalledTimes(2);
    const updateArgs = prisma.family.update.mock.calls[1]?.[0] as {
      data: { inviteCode: string; inviteCodeExpiresAt: Date };
    };
    expect(updateArgs.data.inviteCode).toBe(result.inviteCode);
    expect(updateArgs.data.inviteCodeExpiresAt.getTime() - Date.now()).toBeGreaterThan(
      INVITE_CODE_TTL_MS - 5000,
    );
    expect(prisma.auditLog.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        action: 'family.invite_code_generate',
        targetId: 5n,
      }) as unknown,
    });
  });

  it('listUsers 返回角色、是否自己与脱敏手机号', async () => {
    const { prisma, service } = makeService();
    prisma.familyUser.findMany.mockResolvedValue([
      {
        familyId: 5n,
        userId: 1n,
        role: FAMILY_ROLE_OWNER,
        joinedAt: NOW,
        user: { id: 1n, nickname: '用户8569', phoneEnc: 'enc' },
      },
      {
        familyId: 5n,
        userId: 2n,
        role: FAMILY_ROLE_MANAGER,
        joinedAt: NOW,
        user: { id: 2n, nickname: '用户8000', phoneEnc: 'enc' },
      },
    ]);

    const users = await service.listUsers(5n, 1n);

    expect(users[0]).toMatchObject({
      userId: '1',
      nickname: '用户8569',
      role: FAMILY_ROLE_OWNER,
      isSelf: true,
      phoneMasked: null,
    });
    expect(users[1]).toMatchObject({
      userId: '2',
      role: FAMILY_ROLE_MANAGER,
      isSelf: false,
    });
  });

  it('joinByInviteCode 拒绝格式错误/过期/不存在的邀请码', async () => {
    const { prisma, service } = makeService();

    await expect(service.joinByInviteCode(2n, 'abc', {})).rejects.toThrow(
      BadRequestException,
    );

    prisma.family.findUnique.mockResolvedValue(null);
    await expect(service.joinByInviteCode(2n, '123456', {})).rejects.toThrow(
      BadRequestException,
    );

    prisma.family.findUnique.mockResolvedValue(
      makeFamily({
        inviteCode: '123456',
        inviteCodeExpiresAt: new Date(Date.now() - 1000),
      }),
    );
    await expect(service.joinByInviteCode(2n, '123456', {})).rejects.toThrow(
      BadRequestException,
    );
  });

  it('joinByInviteCode 拒绝已在目标家庭、目标满 5 账号与旧家庭有成员', async () => {
    const { prisma, service } = makeService();
    const target = makeFamily({
      id: 5n,
      inviteCode: '123456',
      inviteCodeExpiresAt: new Date(Date.now() + 60_000),
    });
    prisma.family.findUnique.mockResolvedValue(target);

    prisma.familyUser.findUnique.mockResolvedValue({
      familyId: 5n,
      role: FAMILY_ROLE_MANAGER,
      family: { deletedAt: null, dissolveRequestedAt: null },
    });
    await expect(
      service.joinByInviteCode(2n, '123456', {}),
    ).rejects.toMatchObject({ response: { code: 'FAMILY_ALREADY_MEMBER' } });

    prisma.familyUser.findUnique.mockResolvedValue({
      familyId: 6n,
      role: FAMILY_ROLE_OWNER,
      family: { deletedAt: null, dissolveRequestedAt: null },
    });
    prisma.familyUser.count
      .mockResolvedValueOnce(5)
      .mockResolvedValueOnce(1);
    prisma.member.count.mockResolvedValue(0);
    await expect(
      service.joinByInviteCode(2n, '123456', {}),
    ).rejects.toMatchObject({ response: { code: 'FAMILY_USER_LIMIT_EXCEEDED' } });

    prisma.familyUser.count
      .mockResolvedValueOnce(1)
      .mockResolvedValueOnce(1);
    prisma.member.count.mockResolvedValue(1);
    await expect(
      service.joinByInviteCode(2n, '123456', {}),
    ).rejects.toMatchObject({ response: { code: 'FAMILY_HAS_MEMBERS' } });
  });

  it('joinByInviteCode 成功加入：软删旧家庭、改为管理者、清空当前成员并写审计', async () => {
    const { prisma, service } = makeService();
    const target = makeFamily({
      id: 5n,
      name: '王奶奶的家',
      inviteCode: '123456',
      inviteCodeExpiresAt: new Date(Date.now() + 60_000),
    });
    prisma.family.findUnique.mockResolvedValue(target);
    prisma.familyUser.findUnique
      .mockResolvedValueOnce({
        familyId: 6n,
        role: FAMILY_ROLE_OWNER,
        family: { deletedAt: null, dissolveRequestedAt: null },
      })
      .mockResolvedValueOnce({
        familyId: 5n,
        role: FAMILY_ROLE_MANAGER,
        family: { deletedAt: null, dissolveRequestedAt: null },
      });
    prisma.familyUser.count
      .mockResolvedValueOnce(1)
      .mockResolvedValueOnce(1)
      .mockResolvedValueOnce(2);
    prisma.member.count
      .mockResolvedValueOnce(0)
      .mockResolvedValueOnce(1);

    const result = await service.joinByInviteCode(2n, ' 123456 ', {
      ip: '127.0.0.1',
    });

    expect(result).toMatchObject({ id: '5', myRole: FAMILY_ROLE_MANAGER });
    expect(prisma.familyUser.delete).toHaveBeenCalledWith({
      where: { userId: 2n },
    });
    expect(prisma.familyUser.create).toHaveBeenCalledWith({
      data: { familyId: 5n, userId: 2n, role: FAMILY_ROLE_MANAGER },
    });
    expect(prisma.family.update).toHaveBeenCalledWith({
      where: { id: 6n },
      data: {
        deletedAt: expect.any(Date) as Date,
        inviteCode: null,
        inviteCodeExpiresAt: null,
      },
    });
    expect(prisma.user.update).toHaveBeenCalledWith({
      where: { id: 2n },
      data: { currentMemberId: null },
    });
    expect(prisma.auditLog.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        action: 'family.join',
        targetId: 5n,
      }) as unknown,
    });
  });

  it('joinByInviteCode 按账号限流：超过 10 次返回 429', async () => {
    const { service } = makeService();
    for (let i = 0; i < 10; i += 1) {
      await expect(
        service.joinByInviteCode(2n, 'bad', { ip: `10.0.0.${i}` }),
      ).rejects.toThrow(BadRequestException);
    }
    await expect(
      service.joinByInviteCode(2n, 'bad', { ip: '10.0.0.99' }),
    ).rejects.toMatchObject({
      status: 429,
      response: { code: 'FAMILY_JOIN_RATE_LIMITED' },
    });
  });

  it('removeUser 仅所有者可操作，不能移除所有者，成功移除并写审计', async () => {
    const { prisma, service } = makeService();
    await expect(
      service.removeUser(5n, FAMILY_ROLE_MANAGER, 2n, 3n, {}),
    ).rejects.toThrow(ForbiddenException);

    prisma.familyUser.findUnique.mockResolvedValue(null);
    await expect(
      service.removeUser(5n, FAMILY_ROLE_OWNER, 1n, 3n, {}),
    ).rejects.toThrow(NotFoundException);

    prisma.familyUser.findUnique.mockResolvedValue({
      familyId: 5n,
      userId: 3n,
      role: FAMILY_ROLE_OWNER,
    });
    await expect(
      service.removeUser(5n, FAMILY_ROLE_OWNER, 1n, 3n, {}),
    ).rejects.toThrow(BadRequestException);

    prisma.familyUser.findUnique.mockResolvedValue({
      familyId: 5n,
      userId: 3n,
      role: FAMILY_ROLE_MANAGER,
    });
    expect(
      await service.removeUser(5n, FAMILY_ROLE_OWNER, 1n, 3n, {
        ip: '1.1.1.1',
      }),
    ).toEqual({ removed: true });
    expect(prisma.familyUser.delete).toHaveBeenCalledWith({
      where: { userId: 3n },
    });
    expect(prisma.user.update).toHaveBeenCalledWith({
      where: { id: 3n },
      data: { currentMemberId: null },
    });
    expect(prisma.auditLog.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        action: 'family.remove_user',
        targetId: 3n,
      }) as unknown,
    });
  });

  it('transferOwner 仅所有者可操作，不能转给自己，成功交换角色并写审计', async () => {
    const { prisma, service } = makeService();
    await expect(
      service.transferOwner(5n, FAMILY_ROLE_MANAGER, 2n, 3n, {}),
    ).rejects.toThrow(ForbiddenException);
    await expect(
      service.transferOwner(5n, FAMILY_ROLE_OWNER, 1n, 1n, {}),
    ).rejects.toThrow(BadRequestException);

    prisma.familyUser.findUnique.mockResolvedValue(null);
    await expect(
      service.transferOwner(5n, FAMILY_ROLE_OWNER, 1n, 3n, {}),
    ).rejects.toThrow(NotFoundException);

    prisma.familyUser.findUnique.mockResolvedValue({
      familyId: 5n,
      userId: 3n,
      role: FAMILY_ROLE_MANAGER,
    });
    expect(
      await service.transferOwner(5n, FAMILY_ROLE_OWNER, 1n, 3n, {}),
    ).toEqual({ ownerUserId: '3' });
    expect(prisma.familyUser.update).toHaveBeenCalledWith({
      where: { userId: 3n },
      data: { role: FAMILY_ROLE_OWNER },
    });
    expect(prisma.familyUser.update).toHaveBeenCalledWith({
      where: { userId: 1n },
      data: { role: FAMILY_ROLE_MANAGER },
    });
    expect(prisma.family.update).toHaveBeenCalledWith({
      where: { id: 5n },
      data: { ownerUserId: 3n },
    });
    expect(prisma.auditLog.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        action: 'family.transfer_owner',
        targetId: 3n,
      }) as unknown,
    });
  });

  it('requestDissolve / cancelDissolve 仅所有者可操作，发起后清空邀请码且幂等', async () => {
    const { prisma, service } = makeService();
    await expect(
      service.requestDissolve(5n, FAMILY_ROLE_MANAGER, 2n, {}),
    ).rejects.toThrow(ForbiddenException);
    await expect(
      service.cancelDissolve(5n, FAMILY_ROLE_MANAGER, 2n, {}),
    ).rejects.toThrow(ForbiddenException);

    prisma.family.findUnique.mockResolvedValue(makeFamily());
    const requested = await service.requestDissolve(
      5n,
      FAMILY_ROLE_OWNER,
      1n,
      {},
    );
    expect(
      new Date(requested.dissolveScheduledAt).getTime() -
        new Date(requested.dissolveRequestedAt).getTime(),
    ).toBe(DISSOLVE_COOLDOWN_MS);
    expect(prisma.family.update).toHaveBeenCalledWith({
      where: { id: 5n },
      data: expect.objectContaining({
        dissolveRequestedAt: expect.any(Date) as Date,
        inviteCode: null,
        inviteCodeExpiresAt: null,
      }) as unknown,
    });
    expect(prisma.auditLog.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        action: 'family.dissolve_request',
      }) as unknown,
    });

    prisma.family.update.mockClear();
    prisma.family.findUnique.mockResolvedValue(
      makeFamily({
        dissolveRequestedAt: new Date(requested.dissolveRequestedAt),
      }),
    );
    const again = await service.requestDissolve(5n, FAMILY_ROLE_OWNER, 1n, {});
    expect(again.dissolveRequestedAt).toBe(requested.dissolveRequestedAt);
    expect(prisma.family.update).not.toHaveBeenCalled();

    prisma.family.updateMany.mockResolvedValue({ count: 1 });
    expect(
      await service.cancelDissolve(5n, FAMILY_ROLE_OWNER, 1n, {}),
    ).toEqual({ cancelled: true });
    prisma.family.updateMany.mockResolvedValue({ count: 0 });
    expect(
      await service.cancelDissolve(5n, FAMILY_ROLE_OWNER, 1n, {}),
    ).toEqual({ cancelled: false });
  });

  it('finalizeDissolvedFamily 软删除家庭与全部成员数据并移除账号关系', async () => {
    const { prisma, service } = makeService();
    prisma.family.findUnique.mockResolvedValue(
      makeFamily({
        dissolveRequestedAt: new Date(Date.now() - DISSOLVE_COOLDOWN_MS - 1000),
      }),
    );
    prisma.member.findMany.mockResolvedValue([{ id: 11n }, { id: 12n }]);
    prisma.familyUser.findMany.mockResolvedValue([
      { userId: 1n },
      { userId: 2n },
    ]);

    expect(await service.finalizeDissolvedFamily(5n)).toBe(true);

    expect(prisma.memberHealthItem.updateMany).toHaveBeenCalledWith({
      where: { memberId: { in: [11n, 12n] }, deletedAt: null },
      data: { deletedAt: expect.any(Date) as Date },
    });
    expect(prisma.record.updateMany).toHaveBeenCalled();
    expect(prisma.conversation.updateMany).toHaveBeenCalled();
    expect(prisma.member.updateMany).toHaveBeenCalledWith({
      where: { familyId: 5n, deletedAt: null },
      data: { deletedAt: expect.any(Date) as Date },
    });
    expect(prisma.familyUser.deleteMany).toHaveBeenCalledWith({
      where: { familyId: 5n },
    });
    expect(prisma.user.updateMany).toHaveBeenCalledWith({
      where: { id: { in: [1n, 2n] }, currentMemberId: { not: null } },
      data: { currentMemberId: null },
    });
    expect(prisma.family.update).toHaveBeenCalledWith({
      where: { id: 5n },
      data: expect.objectContaining({
        deletedAt: expect.any(Date) as Date,
        dissolveRequestedAt: null,
      }) as unknown,
    });
    expect(prisma.auditLog.create).toHaveBeenCalledWith({
      data: expect.objectContaining({
        action: 'family.dissolve_completed',
        targetId: 5n,
      }) as unknown,
    });

    prisma.family.findUnique.mockResolvedValue(
      makeFamily({ dissolveRequestedAt: new Date() }),
    );
    expect(await service.finalizeDissolvedFamily(5n)).toBe(false);
    prisma.family.findUnique.mockResolvedValue(makeFamily({ deletedAt: NOW }));
    expect(await service.finalizeDissolvedFamily(5n)).toBe(false);
  });
});
