import { ForbiddenException, NotFoundException } from '@nestjs/common';
import type { PrismaService } from '../prisma/prisma.service.js';
import { ConversationsService } from './conversations.service.js';

const NOW = new Date('2026-12-31T00:00:00.000Z');

function makeConversation(overrides: Record<string, unknown> = {}) {
  return {
    id: 10n,
    memberId: 1n,
    userId: 9n,
    title: null,
    lastMessageAt: null,
    createdAt: NOW,
    updatedAt: NOW,
    deletedAt: null,
    ...overrides,
  };
}

function makePrisma() {
  const prisma = {
    conversation: {
      findMany: vi.fn(),
      findUnique: vi.fn(),
      create: vi.fn(),
      update: vi.fn(),
    },
    message: { findMany: vi.fn() },
    auditLog: { create: vi.fn() },
    $transaction: vi.fn(async (fn: (tx: typeof prisma) => unknown) =>
      fn(prisma),
    ),
  };
  return prisma;
}

function makeService() {
  const prisma = makePrisma();
  const service = new ConversationsService(prisma as unknown as PrismaService);
  return { prisma, service };
}

describe('ConversationsService', () => {
  it('listByMember 只查该成员未删除会话，按更新时间倒序', async () => {
    const { prisma, service } = makeService();
    prisma.conversation.findMany.mockResolvedValue([makeConversation()]);

    const result = await service.listByMember(1n);

    expect(prisma.conversation.findMany).toHaveBeenCalledWith({
      where: { memberId: 1n, deletedAt: null },
      orderBy: [{ updatedAt: 'desc' }, { id: 'desc' }],
    });
    expect(result).toHaveLength(1);
  });

  it('create 记录成员与创建者，空标题存 null', async () => {
    const { prisma, service } = makeService();
    prisma.conversation.create.mockResolvedValue(makeConversation());

    await service.create(1n, 9n, '   ');
    expect(prisma.conversation.create).toHaveBeenCalledWith({
      data: { memberId: 1n, userId: 9n, title: null },
    });

    await service.create(1n, 9n, ' 最近血压 ');
    expect(prisma.conversation.create).toHaveBeenLastCalledWith({
      data: { memberId: 1n, userId: 9n, title: '最近血压' },
    });
  });

  it('getOwned 不存在/已删抛 404，跨家庭抛 403，同家庭返回', async () => {
    const { prisma, service } = makeService();
    prisma.conversation.findUnique.mockResolvedValue(null);
    await expect(service.getOwned(10n, 10n)).rejects.toThrow(NotFoundException);

    prisma.conversation.findUnique.mockResolvedValue({
      ...makeConversation({ deletedAt: NOW }),
      member: { familyId: 10n },
    });
    await expect(service.getOwned(10n, 10n)).rejects.toThrow(NotFoundException);

    prisma.conversation.findUnique.mockResolvedValue({
      ...makeConversation(),
      member: { familyId: 99n },
    });
    await expect(service.getOwned(10n, 10n)).rejects.toThrow(
      ForbiddenException,
    );

    prisma.conversation.findUnique.mockResolvedValue({
      ...makeConversation(),
      member: { familyId: 10n },
    });
    const owned = await service.getOwned(10n, 10n);
    expect(owned.id).toBe(10n);
  });

  it('listMessages 先校验归属，再按时间正序返回', async () => {
    const { prisma, service } = makeService();
    prisma.conversation.findUnique.mockResolvedValue({
      ...makeConversation(),
      member: { familyId: 10n },
    });
    prisma.message.findMany.mockResolvedValue([]);

    await service.listMessages(10n, 10n);

    expect(prisma.message.findMany).toHaveBeenCalledWith({
      where: { conversationId: 10n },
      orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
    });
  });

  it('softDelete 软删会话并写审计日志；跨家庭不写库', async () => {
    const { prisma, service } = makeService();
    prisma.conversation.findUnique.mockResolvedValue({
      ...makeConversation(),
      member: { familyId: 10n },
    });

    await service.softDelete(10n, 10n, {
      userId: 9n,
      ip: '127.0.0.1',
      ua: 'test-agent',
    });

    expect(prisma.conversation.update).toHaveBeenCalledWith({
      where: { id: 10n },
      data: { deletedAt: expect.any(Date) as Date },
    });
    expect(prisma.auditLog.create).toHaveBeenCalledWith({
      data: {
        userId: 9n,
        action: 'conversation.delete',
        targetType: 'conversation',
        targetId: 10n,
        ip: '127.0.0.1',
        ua: 'test-agent',
      },
    });

    prisma.$transaction.mockClear();
    prisma.conversation.findUnique.mockResolvedValue({
      ...makeConversation(),
      member: { familyId: 99n },
    });
    await expect(
      service.softDelete(10n, 10n, { userId: 9n }),
    ).rejects.toThrow(ForbiddenException);
    expect(prisma.$transaction).not.toHaveBeenCalled();
  });
});
