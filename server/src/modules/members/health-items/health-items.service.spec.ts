import { BadRequestException, NotFoundException } from '@nestjs/common';
import { Prisma } from '../../../generated/prisma/client.js';
import type { PrismaService } from '../../prisma/prisma.service.js';
import { parseDateOnly } from '../member-date.js';
import { HealthItemsService } from './health-items.service.js';

const NOW = new Date('2026-12-31T00:00:00.000Z');

function makeItem(overrides: Record<string, unknown> = {}) {
  return {
    id: 5n,
    memberId: 1n,
    type: 1,
    name: '青霉素',
    detail: { reaction: '皮疹' },
    status: 1,
    notedAt: null,
    createdAt: NOW,
    updatedAt: NOW,
    deletedAt: null,
    ...overrides,
  };
}

function makePrisma() {
  const prisma = {
    memberHealthItem: {
      findMany: vi.fn(),
      findFirst: vi.fn(),
      create: vi.fn(),
      update: vi.fn(),
    },
    auditLog: { create: vi.fn() },
    $transaction: vi.fn(async (fn: (tx: typeof prisma) => unknown) =>
      fn(prisma),
    ),
  };
  return prisma;
}

function makeService() {
  const prisma = makePrisma();
  const service = new HealthItemsService(prisma as unknown as PrismaService);
  return { prisma, service };
}

describe('HealthItemsService', () => {
  it('list 按成员查询未删除项，按类型与 id 排序', async () => {
    const { prisma, service } = makeService();
    prisma.memberHealthItem.findMany.mockResolvedValue([makeItem()]);

    const result = await service.list(1n);

    expect(prisma.memberHealthItem.findMany).toHaveBeenCalledWith({
      where: { memberId: 1n, deletedAt: null },
      orderBy: [{ type: 'asc' }, { id: 'asc' }],
    });
    expect(result).toHaveLength(1);
  });

  it('get 未找到或属于其他成员时抛 404 HEALTH_ITEM_NOT_FOUND', async () => {
    const { prisma, service } = makeService();
    prisma.memberHealthItem.findFirst.mockResolvedValue(null);

    let caught: NotFoundException | undefined;
    try {
      await service.get(1n, 5n);
    } catch (error) {
      caught = error as NotFoundException;
    }
    expect(caught).toBeInstanceOf(NotFoundException);
    expect(caught?.getResponse()).toMatchObject({
      code: 'HEALTH_ITEM_NOT_FOUND',
    });
    expect(prisma.memberHealthItem.findFirst).toHaveBeenCalledWith({
      where: { id: 5n, memberId: 1n, deletedAt: null },
    });
  });

  it('create 写入结构化 detail、默认 status=1、notedAt 解析为 UTC 日期', async () => {
    const { prisma, service } = makeService();
    prisma.memberHealthItem.create.mockResolvedValue(makeItem());

    await service.create(1n, {
      type: 3,
      name: '氨氯地平',
      detail: { dose: '5mg', frequency: '每日一次' },
      notedAt: '2024-06-01',
    });

    expect(prisma.memberHealthItem.create).toHaveBeenCalledWith({
      data: {
        memberId: 1n,
        type: 3,
        name: '氨氯地平',
        detail: { dose: '5mg', frequency: '每日一次' },
        status: 1,
        notedAt: parseDateOnly('2024-06-01'),
      },
    });
  });

  it('create 不传 detail 时不写 detail 字段', async () => {
    const { prisma, service } = makeService();
    prisma.memberHealthItem.create.mockResolvedValue(makeItem({ detail: null }));

    await service.create(1n, { type: 5, name: '乙肝疫苗', status: 0 });

    expect(prisma.memberHealthItem.create).toHaveBeenCalledWith({
      data: {
        memberId: 1n,
        type: 5,
        name: '乙肝疫苗',
        status: 0,
        notedAt: null,
      },
    });
  });

  it('create 校验 detail 大小与日期合法性', async () => {
    const { prisma, service } = makeService();

    await expect(
      service.create(1n, {
        type: 2,
        name: '高血压',
        detail: { note: 'x'.repeat(2100) },
      }),
    ).rejects.toMatchObject({
      response: { code: 'HEALTH_ITEM_DETAIL_TOO_LARGE' },
    });
    await expect(
      service.create(1n, { type: 5, name: '疫苗', notedAt: '2026-02-30' }),
    ).rejects.toMatchObject({
      response: { code: 'HEALTH_ITEM_INVALID_DATE' },
    });
    expect(prisma.memberHealthItem.create).not.toHaveBeenCalled();
  });

  it('update 只更新传入字段，detail 传 null 写 DbNull', async () => {
    const { prisma, service } = makeService();
    prisma.memberHealthItem.findFirst.mockResolvedValue(makeItem());
    prisma.memberHealthItem.update.mockResolvedValue(makeItem());

    await service.update(1n, 5n, {
      name: '头孢',
      detail: null,
      notedAt: null,
      status: 0,
    });

    expect(prisma.memberHealthItem.update).toHaveBeenCalledWith({
      where: { id: 5n },
      data: {
        name: '头孢',
        detail: Prisma.DbNull,
        status: 0,
        notedAt: null,
      },
    });
  });

  it('update 空对象直接返回原项，不写库', async () => {
    const { prisma, service } = makeService();
    const existing = makeItem();
    prisma.memberHealthItem.findFirst.mockResolvedValue(existing);

    const result = await service.update(1n, 5n, {});

    expect(result).toBe(existing);
    expect(prisma.memberHealthItem.update).not.toHaveBeenCalled();
  });

  it('softDelete 软删档案项并写审计日志', async () => {
    const { prisma, service } = makeService();
    prisma.memberHealthItem.findFirst.mockResolvedValue(makeItem());

    await service.softDelete(1n, 5n, {
      userId: 9n,
      ip: '10.0.0.1',
      ua: 'test-agent',
    });

    expect(prisma.memberHealthItem.update).toHaveBeenCalledWith({
      where: { id: 5n },
      data: { deletedAt: expect.any(Date) as Date },
    });
    expect(prisma.auditLog.create).toHaveBeenCalledWith({
      data: {
        userId: 9n,
        action: 'health_item.delete',
        targetType: 'member_health_item',
        targetId: 5n,
        ip: '10.0.0.1',
        ua: 'test-agent',
      },
    });
  });

  it('softDelete 找不到时抛 404 且不写库', async () => {
    const { prisma, service } = makeService();
    prisma.memberHealthItem.findFirst.mockResolvedValue(null);

    await expect(service.softDelete(1n, 5n, { userId: 9n })).rejects.toThrow(
      NotFoundException,
    );
    expect(prisma.$transaction).not.toHaveBeenCalled();
  });

  it('toPublic 输出字符串 id、对象 detail 与 YYYY-MM-DD 日期', () => {
    const { service } = makeService();
    const pub = service.toPublic(
      makeItem({ notedAt: parseDateOnly('2024-06-01') }),
    );
    expect(pub).toEqual({
      id: '5',
      type: 1,
      name: '青霉素',
      detail: { reaction: '皮疹' },
      status: 1,
      notedAt: '2024-06-01',
      createdAt: NOW.toISOString(),
      updatedAt: NOW.toISOString(),
    });
    expect(service.toPublic(makeItem({ detail: ['a'] })).detail).toBeNull();
    expect(service.toPublic(makeItem({ detail: null })).detail).toBeNull();
  });

  it('detail 非对象时抛出 400（防御性校验）', async () => {
    const { service } = makeService();
    await expect(
      service.create(1n, {
        type: 1,
        name: '测试',
        detail: [] as unknown as Record<string, unknown>,
      }),
    ).rejects.toBeInstanceOf(BadRequestException);
  });
});
