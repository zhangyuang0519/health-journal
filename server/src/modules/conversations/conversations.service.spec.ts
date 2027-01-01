import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  NotFoundException,
} from '@nestjs/common';
import type { PrismaService } from '../prisma/prisma.service.js';
import type { RedisService } from '../redis/redis.service.js';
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
    message: { findMany: vi.fn(), findFirst: vi.fn(), update: vi.fn() },
    memberHealthItem: { create: vi.fn() },
    auditLog: { create: vi.fn() },
    $transaction: vi.fn(async (fn: (tx: typeof prisma) => unknown) =>
      fn(prisma),
    ),
  };
  return prisma;
}

function makeService() {
  const prisma = makePrisma();
  const redis = { client: { del: vi.fn(async () => 1) } };
  const service = new ConversationsService(
    prisma as unknown as PrismaService,
    redis as unknown as RedisService,
  );
  return { prisma, redis, service };
}

function makeAssistantMessage(meta: unknown) {
  return {
    id: 20n,
    conversationId: 10n,
    role: 2,
    content: '回答',
    meta,
    createdAt: NOW,
  };
}

function ownedConversation() {
  return {
    ...makeConversation(),
    member: { familyId: 10n },
  };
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

  it('confirmProfileProposal 按服务端保存的提议写入健康档案、更新 meta、写审计并失效缓存', async () => {
    const { prisma, redis, service } = makeService();
    prisma.conversation.findUnique.mockResolvedValue(ownedConversation());
    const proposal = {
      id: 'prop_1',
      itemType: 1,
      name: '青霉素',
      detail: { reaction: '皮疹' },
      status: 'pending',
    };
    prisma.message.findFirst.mockResolvedValue(
      makeAssistantMessage({ profileProposals: [proposal] }),
    );
    prisma.memberHealthItem.create.mockResolvedValue({ id: 77n });
    prisma.message.update.mockImplementation(
      async ({ data }: { data: Record<string, unknown> }) => ({
        ...makeAssistantMessage(data.meta),
      }),
    );

    const updated = await service.confirmProfileProposal(
      10n,
      10n,
      20n,
      0,
      { userId: 9n, ip: '127.0.0.1', ua: 'test-agent' },
    );

    expect(prisma.memberHealthItem.create).toHaveBeenCalledWith({
      data: {
        memberId: 1n,
        type: 1,
        name: '青霉素',
        detail: { reaction: '皮疹' },
        status: 1,
      },
    });
    const updateArgs = prisma.message.update.mock.calls[0]?.[0] as {
      where: { id: bigint };
      data: { meta: { profileProposals: Array<Record<string, unknown>> } };
    };
    expect(updateArgs.where).toEqual({ id: 20n });
    expect(updateArgs.data.meta.profileProposals[0]).toMatchObject({
      status: 'confirmed',
      itemId: '77',
    });
    expect(prisma.auditLog.create).toHaveBeenCalledWith({
      data: {
        userId: 9n,
        action: 'health_item.create_from_chat',
        targetType: 'member_health_item',
        targetId: 77n,
        ip: '127.0.0.1',
        ua: 'test-agent',
      },
    });
    expect(redis.client.del).toHaveBeenCalledWith('ai:member-context:1');
    expect(updated.id).toBe(20n);
  });

  it('confirmProfileProposal 重复确认幂等；已忽略报 409；越界/非法索引与不存在报错', async () => {
    const { prisma, service } = makeService();
    prisma.conversation.findUnique.mockResolvedValue(ownedConversation());
    const confirmed = {
      id: 'prop_1',
      itemType: 1,
      name: '青霉素',
      status: 'confirmed',
      itemId: '77',
    };
    const message = makeAssistantMessage({ profileProposals: [confirmed] });
    prisma.message.findFirst.mockResolvedValue(message);

    const again = await service.confirmProfileProposal(10n, 10n, 20n, 0, {
      userId: 9n,
    });
    expect(again).toBe(message);
    expect(prisma.memberHealthItem.create).not.toHaveBeenCalled();

    prisma.message.findFirst.mockResolvedValue(
      makeAssistantMessage({
        profileProposals: [{ ...confirmed, status: 'dismissed' }],
      }),
    );
    await expect(
      service.confirmProfileProposal(10n, 10n, 20n, 0, { userId: 9n }),
    ).rejects.toThrow(ConflictException);

    await expect(
      service.confirmProfileProposal(10n, 10n, 20n, -1, { userId: 9n }),
    ).rejects.toThrow(BadRequestException);

    await expect(
      service.confirmProfileProposal(10n, 10n, 20n, 3, { userId: 9n }),
    ).rejects.toThrow(NotFoundException);

    prisma.message.findFirst.mockResolvedValue(null);
    await expect(
      service.confirmProfileProposal(10n, 10n, 20n, 0, { userId: 9n }),
    ).rejects.toThrow(NotFoundException);

    // 跨家庭：不开启事务、不创建档案
    prisma.$transaction.mockClear();
    prisma.conversation.findUnique.mockResolvedValue({
      ...makeConversation(),
      member: { familyId: 99n },
    });
    await expect(
      service.confirmProfileProposal(10n, 10n, 20n, 0, { userId: 9n }),
    ).rejects.toThrow(ForbiddenException);
    expect(prisma.$transaction).not.toHaveBeenCalled();
  });

  it('dismissProfileProposal 只更新提议状态；已确认报 409', async () => {
    const { prisma, service } = makeService();
    prisma.conversation.findUnique.mockResolvedValue(ownedConversation());
    const pending = {
      id: 'prop_1',
      itemType: 3,
      name: '氨氯地平',
      status: 'pending',
    };
    prisma.message.findFirst.mockResolvedValue(
      makeAssistantMessage({ profileProposals: [pending] }),
    );
    prisma.message.update.mockImplementation(
      async ({ data }: { data: Record<string, unknown> }) => ({
        ...makeAssistantMessage(data.meta),
      }),
    );

    await service.dismissProfileProposal(10n, 10n, 20n, 0);

    const updateArgs = prisma.message.update.mock.calls[0]?.[0] as {
      data: { meta: { profileProposals: Array<Record<string, unknown>> } };
    };
    expect(updateArgs.data.meta.profileProposals[0]).toMatchObject({
      status: 'dismissed',
    });
    expect(prisma.memberHealthItem.create).not.toHaveBeenCalled();

    prisma.message.findFirst.mockResolvedValue(
      makeAssistantMessage({
        profileProposals: [{ ...pending, status: 'confirmed' }],
      }),
    );
    await expect(
      service.dismissProfileProposal(10n, 10n, 20n, 0),
    ).rejects.toThrow(ConflictException);
  });
});
