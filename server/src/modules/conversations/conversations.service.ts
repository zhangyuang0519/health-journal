import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
  Optional,
} from '@nestjs/common';
import {
  Prisma,
  type Conversation,
  type Message,
} from '../../generated/prisma/client.js';
import { invalidateMemberContext } from '../../common/utils/member-context-cache.js';
import { parseStoredMeta } from '../ai/chat-tools.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { RedisService } from '../redis/redis.service.js';

export type OwnedConversation = Conversation & {
  member: { familyId: bigint };
};

export interface ConversationDeleteAudit {
  userId: bigint;
  ip?: string | null;
  ua?: string | null;
}

export type ProposalAudit = ConversationDeleteAudit;

@Injectable()
export class ConversationsService {
  constructor(
    private readonly prisma: PrismaService,
    @Optional() private readonly redis?: RedisService,
  ) {}

  async listByMember(memberId: bigint): Promise<Conversation[]> {
    return this.prisma.conversation.findMany({
      where: { memberId, deletedAt: null },
      orderBy: [{ updatedAt: 'desc' }, { id: 'desc' }],
    });
  }

  async create(
    memberId: bigint,
    userId: bigint,
    title?: string,
  ): Promise<Conversation> {
    const normalized = title?.trim();
    return this.prisma.conversation.create({
      data: {
        memberId,
        userId,
        title: normalized && normalized.length > 0 ? normalized : null,
      },
    });
  }

  /** 校验会话归属：不存在/已删 404，属于其他家庭 403 */
  async getOwned(
    familyId: bigint,
    conversationId: bigint,
  ): Promise<OwnedConversation> {
    const conversation = await this.prisma.conversation.findUnique({
      where: { id: conversationId },
      include: { member: { select: { familyId: true } } },
    });
    if (!conversation || conversation.deletedAt) {
      throw new NotFoundException({
        code: 'CONVERSATION_NOT_FOUND',
        message: '会话不存在',
      });
    }
    if (conversation.member.familyId !== familyId) {
      throw new ForbiddenException({
        code: 'FAMILY_FORBIDDEN',
        message: '无权访问该会话',
      });
    }
    return conversation;
  }

  async listMessages(
    familyId: bigint,
    conversationId: bigint,
  ): Promise<Message[]> {
    await this.getOwned(familyId, conversationId);
    return this.prisma.message.findMany({
      where: { conversationId },
      orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
    });
  }

  /**
   * 确认“记入档案”提议（步骤 19）：使用服务端保存的提议内容入库，
   * 不信任客户端提交的数据；重复确认幂等，返回更新后的消息。
   */
  async confirmProfileProposal(
    familyId: bigint,
    conversationId: bigint,
    messageId: bigint,
    index: number,
    audit: ProposalAudit,
  ): Promise<Message> {
    const conversation = await this.getOwned(familyId, conversationId);
    assertProposalIndex(index);

    const updated = await this.prisma.$transaction(async (tx) => {
      const message = await this.loadProposalMessage(
        tx,
        conversationId,
        messageId,
      );
      const meta = parseStoredMeta(message.meta);
      const proposals = meta.profileProposals ?? [];
      const proposal = proposals[index];
      if (!proposal) throw proposalNotFound();
      if (proposal.status === 'confirmed') return message;
      if (proposal.status === 'dismissed') throw proposalDismissed();

      const item = await tx.memberHealthItem.create({
        data: {
          memberId: conversation.memberId,
          type: proposal.itemType,
          name: proposal.name,
          ...(proposal.detail
            ? { detail: proposal.detail as Prisma.InputJsonValue }
            : {}),
          status: 1,
        },
      });
      const nextProposals = proposals.map((itemProposal, itemIndex) =>
        itemIndex === index
          ? {
              ...itemProposal,
              status: 'confirmed' as const,
              itemId: item.id.toString(),
            }
          : itemProposal,
      );
      const saved = await tx.message.update({
        where: { id: messageId },
        data: {
          meta: {
            ...meta,
            profileProposals: nextProposals,
          } as unknown as Prisma.InputJsonValue,
        },
      });
      await tx.auditLog.create({
        data: {
          userId: audit.userId,
          action: 'health_item.create_from_chat',
          targetType: 'member_health_item',
          targetId: item.id,
          ip: audit.ip ?? null,
          ua: audit.ua ?? null,
        },
      });
      return saved;
    });

    await invalidateMemberContext(this.redis, conversation.memberId);
    return updated;
  }

  /** 忽略“记入档案”提议：仅更新状态，不写档案；返回更新后的消息 */
  async dismissProfileProposal(
    familyId: bigint,
    conversationId: bigint,
    messageId: bigint,
    index: number,
  ): Promise<Message> {
    await this.getOwned(familyId, conversationId);
    assertProposalIndex(index);

    return this.prisma.$transaction(async (tx) => {
      const message = await this.loadProposalMessage(
        tx,
        conversationId,
        messageId,
      );
      const meta = parseStoredMeta(message.meta);
      const proposals = meta.profileProposals ?? [];
      const proposal = proposals[index];
      if (!proposal) throw proposalNotFound();
      if (proposal.status === 'dismissed') return message;
      if (proposal.status === 'confirmed') throw proposalConfirmed();
      const nextProposals = proposals.map((itemProposal, itemIndex) =>
        itemIndex === index
          ? { ...itemProposal, status: 'dismissed' as const }
          : itemProposal,
      );
      return tx.message.update({
        where: { id: messageId },
        data: {
          meta: {
            ...meta,
            profileProposals: nextProposals,
          } as unknown as Prisma.InputJsonValue,
        },
      });
    });
  }

  private async loadProposalMessage(
    tx: Prisma.TransactionClient,
    conversationId: bigint,
    messageId: bigint,
  ): Promise<Message> {
    const message = await tx.message.findFirst({
      where: { id: messageId, conversationId },
    });
    if (!message || message.role !== 2) {
      throw new NotFoundException({
        code: 'MESSAGE_NOT_FOUND',
        message: '消息不存在',
      });
    }
    return message;
  }

  async softDelete(
    familyId: bigint,
    conversationId: bigint,
    audit: ConversationDeleteAudit,
  ): Promise<void> {
    await this.getOwned(familyId, conversationId);
    await this.prisma.$transaction(async (tx) => {
      await tx.conversation.update({
        where: { id: conversationId },
        data: { deletedAt: new Date() },
      });
      await tx.auditLog.create({
        data: {
          userId: audit.userId,
          action: 'conversation.delete',
          targetType: 'conversation',
          targetId: conversationId,
          ip: audit.ip ?? null,
          ua: audit.ua ?? null,
        },
      });
    });
  }
}

function assertProposalIndex(index: number): void {
  if (!Number.isInteger(index) || index < 0 || index > 99) {
    throw new BadRequestException({
      code: 'PROFILE_PROPOSAL_INVALID_INDEX',
      message: '提议索引不正确',
    });
  }
}

function proposalNotFound(): NotFoundException {
  return new NotFoundException({
    code: 'PROFILE_PROPOSAL_NOT_FOUND',
    message: '档案提议不存在',
  });
}

function proposalDismissed(): ConflictException {
  return new ConflictException({
    code: 'PROFILE_PROPOSAL_DISMISSED',
    message: '该提议已忽略',
  });
}

function proposalConfirmed(): ConflictException {
  return new ConflictException({
    code: 'PROFILE_PROPOSAL_CONFIRMED',
    message: '该提议已记入档案',
  });
}
