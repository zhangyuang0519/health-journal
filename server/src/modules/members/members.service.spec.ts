import { HttpException, NotFoundException } from '@nestjs/common';
import type { PrismaService } from '../prisma/prisma.service.js';
import { MembersService, MAX_MEMBERS_PER_FAMILY } from './members.service.js';

const NOW = new Date('2026-12-31T00:00:00.000Z');

function makeMember(overrides: Record<string, unknown> = {}) {
  return {
    id: 1n,
    familyId: 10n,
    name: '王奶奶',
    gender: 2,
    birthDate: null,
    heightCm: null,
    weightKg: null,
    bloodType: null,
    relation: '奶奶',
    isManaged: false,
    emergencyContactEnc: null,
    extra: null,
    createdAt: NOW,
    updatedAt: NOW,
    deletedAt: null,
    ...overrides,
  };
}

function makePrisma() {
  const prisma = {
    member: {
      findMany: vi.fn(),
      findFirst: vi.fn(),
      findUnique: vi.fn(),
      count: vi.fn(),
      create: vi.fn(),
      update: vi.fn(),
    },
    user: { updateMany: vi.fn() },
    auditLog: { create: vi.fn() },
    $transaction: vi.fn(async (fn: (tx: typeof prisma) => unknown) =>
      fn(prisma),
    ),
  };
  return prisma;
}

function makeService() {
  const prisma = makePrisma();
  const service = new MembersService(prisma as unknown as PrismaService);
  return { prisma, service };
}

describe('MembersService', () => {
  it('list 只查当前家庭未删除成员，按 id 升序', async () => {
    const { prisma, service } = makeService();
    prisma.member.findMany.mockResolvedValue([makeMember()]);

    const result = await service.list(10n);

    expect(prisma.member.findMany).toHaveBeenCalledWith({
      where: { familyId: 10n, deletedAt: null },
      orderBy: { id: 'asc' },
    });
    expect(result).toHaveLength(1);
  });

  it('get 未找到/不属于当前家庭时抛 404 MEMBER_NOT_FOUND', async () => {
    const { prisma, service } = makeService();
    prisma.member.findFirst.mockResolvedValue(null);

    await expect(service.get(10n, 1n)).rejects.toThrow(NotFoundException);
    expect(prisma.member.findFirst).toHaveBeenCalledWith({
      where: { id: 1n, familyId: 10n, deletedAt: null },
    });
  });

  it('create 写入成员并规范化称谓（trim、空串转 null）', async () => {
    const { prisma, service } = makeService();
    prisma.member.count.mockResolvedValue(0);
    prisma.member.create.mockResolvedValue(
      makeMember({ name: '小明', relation: null, gender: 0 }),
    );

    await service.create(10n, { name: '小明', relation: '   ' });

    expect(prisma.member.create).toHaveBeenCalledWith({
      data: {
        familyId: 10n,
        name: '小明',
        relation: null,
        gender: 0,
        isManaged: false,
      },
    });
  });

  it('create 超过每家庭 8 人上限时抛 409 MEMBER_LIMIT_EXCEEDED', async () => {
    const { prisma, service } = makeService();
    prisma.member.count.mockResolvedValue(MAX_MEMBERS_PER_FAMILY);

    let caught: HttpException | undefined;
    try {
      await service.create(10n, { name: '第九位' });
    } catch (error) {
      caught = error as HttpException;
    }

    expect(caught).toBeInstanceOf(HttpException);
    expect(caught?.getStatus()).toBe(409);
    expect(caught?.getResponse()).toMatchObject({
      code: 'MEMBER_LIMIT_EXCEEDED',
    });
    expect(prisma.member.create).not.toHaveBeenCalled();
  });

  it('update 只更新传入字段，称谓清空为 null', async () => {
    const { prisma, service } = makeService();
    prisma.member.findFirst.mockResolvedValue(makeMember());
    prisma.member.update.mockResolvedValue(
      makeMember({ name: '王阿姨', relation: null }),
    );

    await service.update(10n, 1n, { name: '王阿姨', relation: '' });

    expect(prisma.member.update).toHaveBeenCalledWith({
      where: { id: 1n },
      data: { name: '王阿姨', relation: null },
    });
  });

  it('update 空对象直接返回原成员，不写库', async () => {
    const { prisma, service } = makeService();
    const existing = makeMember();
    prisma.member.findFirst.mockResolvedValue(existing);

    const result = await service.update(10n, 1n, {});

    expect(result).toBe(existing);
    expect(prisma.member.update).not.toHaveBeenCalled();
  });

  it('softDelete 软删成员、清空所有账号当前成员并写审计日志', async () => {
    const { prisma, service } = makeService();
    prisma.member.findFirst.mockResolvedValue(makeMember());

    await service.softDelete(10n, 1n, {
      userId: 9n,
      ip: '10.0.0.1',
      ua: 'test-agent',
    });

    expect(prisma.member.update).toHaveBeenCalledWith({
      where: { id: 1n },
      data: { deletedAt: expect.any(Date) as Date },
    });
    expect(prisma.user.updateMany).toHaveBeenCalledWith({
      where: { currentMemberId: 1n },
      data: { currentMemberId: null },
    });
    expect(prisma.auditLog.create).toHaveBeenCalledWith({
      data: {
        userId: 9n,
        action: 'member.delete',
        targetType: 'member',
        targetId: 1n,
        ip: '10.0.0.1',
        ua: 'test-agent',
      },
    });
  });

  it('softDelete 找不到成员时抛 404 且不写库', async () => {
    const { prisma, service } = makeService();
    prisma.member.findFirst.mockResolvedValue(null);

    await expect(
      service.softDelete(10n, 1n, { userId: 9n }),
    ).rejects.toThrow(NotFoundException);
    expect(prisma.$transaction).not.toHaveBeenCalled();
  });

  it('toPublic 输出字符串 id 与基础字段', () => {
    const { service } = makeService();
    expect(service.toPublic(makeMember())).toEqual({
      id: '1',
      name: '王奶奶',
      gender: 2,
      relation: '奶奶',
      isManaged: false,
      createdAt: NOW.toISOString(),
      updatedAt: NOW.toISOString(),
    });
  });
});
