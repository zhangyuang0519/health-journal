import {
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import type { Conversation, Message } from '../../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';

export type OwnedConversation = Conversation & {
  member: { familyId: bigint };
};

export interface ConversationDeleteAudit {
  userId: bigint;
  ip?: string | null;
  ua?: string | null;
}

@Injectable()
export class ConversationsService {
  constructor(private readonly prisma: PrismaService) {}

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
