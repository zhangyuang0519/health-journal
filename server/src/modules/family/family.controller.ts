import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  NotFoundException,
  Param,
  Post,
  Req,
  UseGuards,
} from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import type { Request } from 'express';
import {
  CurrentUser,
  type AuthUser,
} from '../../common/decorators/current-user.decorator.js';
import { CurrentFamily } from '../../common/decorators/current-family.decorator.js';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import { JoinFamilyDto } from './dto/join-family.dto.js';
import { TransferOwnerDto } from './dto/transfer-owner.dto.js';
import { FamilyService, type FamilyAudit, type FamilyMembership } from './family.service.js';

@ApiTags('家庭')
@ApiBearerAuth()
@UseGuards(FamilyAccessGuard)
@Controller('families')
export class FamilyController {
  constructor(private readonly family: FamilyService) {}

  @Get('current')
  @ApiOperation({ summary: '当前家庭信息（名称、我的角色、邀请码状态、解散冷静期）' })
  async current(
    @CurrentFamily() membership: FamilyMembership,
    @CurrentUser() user: AuthUser,
  ) {
    return this.family.getCurrent(membership.familyId, user.id);
  }

  @Post('current/invite-code')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '生成/重置 6 位邀请码（7 天有效，所有者与管理者可操作）' })
  async generateInviteCode(
    @CurrentFamily() membership: FamilyMembership,
    @CurrentUser() user: AuthUser,
    @Req() req: Request,
  ) {
    return this.family.generateInviteCode(
      membership.familyId,
      auditOf(user, req),
    );
  }

  @Get('current/users')
  @ApiOperation({ summary: '当前家庭账号列表（昵称、脱敏手机号、角色）' })
  async users(
    @CurrentFamily() membership: FamilyMembership,
    @CurrentUser() user: AuthUser,
  ) {
    return this.family.listUsers(membership.familyId, user.id);
  }

  @Post('join')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({
    summary: '凭邀请码加入其他家庭（角色为管理者；旧家庭为空时自动解散）',
  })
  async join(
    @CurrentUser() user: AuthUser,
    @Body() dto: JoinFamilyDto,
    @Req() req: Request,
  ) {
    return this.family.joinByInviteCode(user.id, dto.inviteCode, auditOf(user, req));
  }

  @Delete('current/users/:uid')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '移除家庭账号（仅所有者；被移除者立即失去访问权）' })
  async removeUser(
    @CurrentFamily() membership: FamilyMembership,
    @CurrentUser() user: AuthUser,
    @Param('uid') uid: string,
    @Req() req: Request,
  ) {
    return this.family.removeUser(
      membership.familyId,
      membership.role,
      user.id,
      parseUserId(uid),
      auditOf(user, req),
    );
  }

  @Post('current/transfer')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '转让所有者（仅所有者；目标须为同家庭管理者）' })
  async transfer(
    @CurrentFamily() membership: FamilyMembership,
    @CurrentUser() user: AuthUser,
    @Body() dto: TransferOwnerDto,
    @Req() req: Request,
  ) {
    return this.family.transferOwner(
      membership.familyId,
      membership.role,
      user.id,
      BigInt(dto.userId),
      auditOf(user, req),
    );
  }

  @Post('current/dissolve')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '发起解散家庭（仅所有者；7 天冷静期后可取消）' })
  async dissolve(
    @CurrentFamily() membership: FamilyMembership,
    @CurrentUser() user: AuthUser,
    @Req() req: Request,
  ) {
    return this.family.requestDissolve(
      membership.familyId,
      membership.role,
      user.id,
      auditOf(user, req),
    );
  }

  @Post('current/dissolve/cancel')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '取消解散申请（仅所有者，冷静期内有效）' })
  async cancelDissolve(
    @CurrentFamily() membership: FamilyMembership,
    @CurrentUser() user: AuthUser,
    @Req() req: Request,
  ) {
    return this.family.cancelDissolve(
      membership.familyId,
      membership.role,
      user.id,
      auditOf(user, req),
    );
  }
}

function auditOf(user: AuthUser, req: Request): FamilyAudit {
  return {
    userId: user.id,
    ip: req.ip ?? null,
    ua:
      typeof req.headers['user-agent'] === 'string'
        ? req.headers['user-agent']
        : null,
  };
}

function parseUserId(raw: string): bigint {
  if (!/^\d+$/.test(raw)) {
    throw new NotFoundException({
      code: 'FAMILY_USER_NOT_FOUND',
      message: '家庭账号不存在',
    });
  }
  return BigInt(raw);
}
