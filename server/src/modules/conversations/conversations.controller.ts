import {
  BadRequestException,
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpException,
  HttpStatus,
  Logger,
  NotFoundException,
  Param,
  Post,
  Query,
  Req,
  Res,
  UseGuards,
} from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import type { Request, Response } from 'express';
import {
  CurrentUser,
  type AuthUser,
} from '../../common/decorators/current-user.decorator.js';
import { CurrentFamily } from '../../common/decorators/current-family.decorator.js';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import { ChatService } from '../ai/chat.service.js';
import type { FamilyMembership } from '../family/family.service.js';
import { MembersService } from '../members/members.service.js';
import {
  toPublicConversation,
  toPublicMessage,
} from './conversation-mappers.js';
import { ConversationsService } from './conversations.service.js';
import { CreateConversationDto } from './dto/create-conversation.dto.js';
import { ListConversationsQueryDto } from './dto/list-conversations-query.dto.js';
import { SendMessageDto } from './dto/send-message.dto.js';

@ApiTags('AI 会话')
@ApiBearerAuth()
@UseGuards(FamilyAccessGuard)
@Controller('conversations')
export class ConversationsController {
  private readonly logger = new Logger(ConversationsController.name);

  constructor(
    private readonly conversations: ConversationsService,
    private readonly members: MembersService,
    private readonly chat: ChatService,
  ) {}

  @Get()
  @ApiOperation({ summary: '某成员（member_id）的会话列表' })
  async list(
    @CurrentFamily() family: FamilyMembership,
    @Query() query: ListConversationsQueryDto,
  ) {
    const member = await this.members.getForFamily(
      family.familyId,
      BigInt(query.member_id),
    );
    const rows = await this.conversations.listByMember(member.id);
    return rows.map(toPublicConversation);
  }

  @Post()
  @ApiOperation({ summary: '新建会话（归属于成员）' })
  async create(
    @CurrentFamily() family: FamilyMembership,
    @CurrentUser() user: AuthUser,
    @Body() dto: CreateConversationDto,
  ) {
    const member = await this.members.getForFamily(
      family.familyId,
      BigInt(dto.member_id),
    );
    const conversation = await this.conversations.create(
      member.id,
      user.id,
      dto.title,
    );
    return toPublicConversation(conversation);
  }

  @Delete(':conversationId')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '删除会话（软删除，写审计日志）' })
  async remove(
    @CurrentFamily() family: FamilyMembership,
    @Param('conversationId') conversationId: string,
    @CurrentUser() user: AuthUser,
    @Req() req: Request,
  ) {
    await this.conversations.softDelete(
      family.familyId,
      parseConversationId(conversationId),
      {
        userId: user.id,
        ip: req.ip ?? null,
        ua: typeof req.headers['user-agent'] === 'string'
          ? req.headers['user-agent']
          : null,
      },
    );
    return { deleted: true };
  }

  @Get(':conversationId/messages')
  @ApiOperation({ summary: '会话消息历史（按时间正序）' })
  async messages(
    @CurrentFamily() family: FamilyMembership,
    @Param('conversationId') conversationId: string,
  ) {
    const rows = await this.conversations.listMessages(
      family.familyId,
      parseConversationId(conversationId),
    );
    return rows.map(toPublicMessage);
  }

  @Post(':conversationId/messages/:messageId/profile-proposals/:index/confirm')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '确认“记入档案”提议并写入健康档案（步骤 19）' })
  async confirmProposal(
    @CurrentFamily() family: FamilyMembership,
    @Param('conversationId') conversationId: string,
    @Param('messageId') messageId: string,
    @Param('index') index: string,
    @CurrentUser() user: AuthUser,
    @Req() req: Request,
  ) {
    const updated = await this.conversations.confirmProfileProposal(
      family.familyId,
      parseConversationId(conversationId),
      parseMessageId(messageId),
      parseProposalIndex(index),
      {
        userId: user.id,
        ip: req.ip ?? null,
        ua:
          typeof req.headers['user-agent'] === 'string'
            ? req.headers['user-agent']
            : null,
      },
    );
    return toPublicMessage(updated);
  }

  @Post(':conversationId/messages/:messageId/profile-proposals/:index/dismiss')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '忽略“记入档案”提议（不写档案）' })
  async dismissProposal(
    @CurrentFamily() family: FamilyMembership,
    @Param('conversationId') conversationId: string,
    @Param('messageId') messageId: string,
    @Param('index') index: string,
  ) {
    const updated = await this.conversations.dismissProfileProposal(
      family.familyId,
      parseConversationId(conversationId),
      parseMessageId(messageId),
      parseProposalIndex(index),
    );
    return toPublicMessage(updated);
  }

  @Post(':conversationId/messages')
  @ApiOperation({
    summary: '发送消息并流式返回 AI 回答（SSE：delta / done / error）',
  })
  async sendMessage(
    @CurrentFamily() family: FamilyMembership,
    @Param('conversationId') conversationId: string,
    @Body() dto: SendMessageDto,
    @CurrentUser() user: AuthUser,
    @Res() res: Response,
  ) {
    const conversation = await this.conversations.getOwned(
      family.familyId,
      parseConversationId(conversationId),
    );
    // 模型未配置时在建立 SSE 前返回 503 JSON，便于客户端直接提示
    this.chat.assertAvailable();

    res.status(HttpStatus.OK);
    res.setHeader('Content-Type', 'text/event-stream; charset=utf-8');
    res.setHeader('Cache-Control', 'no-cache, no-transform');
    res.setHeader('Connection', 'keep-alive');
    res.setHeader('X-Accel-Buffering', 'no');
    res.flushHeaders();

    const writeEvent = (event: string, data: unknown): void => {
      if (res.writableEnded || res.destroyed) return;
      res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
    };

    try {
      for await (const event of this.chat.streamReply({
        userId: user.id,
        conversation: {
          id: conversation.id,
          memberId: conversation.memberId,
        },
        content: dto.content,
      })) {
        if (event.type === 'delta') {
          writeEvent('delta', { content: event.content });
        } else {
          writeEvent('done', {
            userMessage: event.userMessage,
            assistantMessage: event.assistantMessage,
            conversation: event.conversation,
          });
        }
      }
    } catch (error) {
      this.logger.error(`AI 问答流式失败: ${safeErrorTag(error)}`);
      writeEvent('error', {
        code: 'AI_SERVICE_ERROR',
        message: 'AI 服务暂时不可用，请稍后重试',
      });
    } finally {
      if (!res.destroyed && !res.writableEnded) {
        res.end();
      }
    }
  }
}

function parseConversationId(raw: string): bigint {
  if (!/^\d+$/.test(raw)) {
    throw new NotFoundException({
      code: 'CONVERSATION_NOT_FOUND',
      message: '会话不存在',
    });
  }
  return BigInt(raw);
}

function parseMessageId(raw: string): bigint {
  if (!/^\d+$/.test(raw)) {
    throw new NotFoundException({
      code: 'MESSAGE_NOT_FOUND',
      message: '消息不存在',
    });
  }
  return BigInt(raw);
}

function parseProposalIndex(raw: string): number {
  if (!/^\d+$/.test(raw)) {
    throw new BadRequestException({
      code: 'PROFILE_PROPOSAL_INVALID_INDEX',
      message: '提议索引不正确',
    });
  }
  return Number(raw);
}

function safeErrorTag(error: unknown): string {
  if (error instanceof HttpException) {
    return `HttpException(${error.getStatus()})`;
  }
  if (error instanceof Error) {
    return error.name || 'Error';
  }
  return 'UnknownError';
}
