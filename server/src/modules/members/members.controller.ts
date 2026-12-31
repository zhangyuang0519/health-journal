import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  Post,
  Put,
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
import type { FamilyMembership } from '../family/family.service.js';
import { CreateMemberDto } from './dto/create-member.dto.js';
import { UpdateMemberDto } from './dto/update-member.dto.js';
import { MembersService } from './members.service.js';

@ApiTags('成员')
@ApiBearerAuth()
@UseGuards(FamilyAccessGuard)
@Controller('members')
export class MembersController {
  constructor(private readonly members: MembersService) {}

  @Get()
  @ApiOperation({ summary: '当前家庭的健康成员列表' })
  async list(@CurrentFamily() family: FamilyMembership) {
    const members = await this.members.list(family.familyId);
    return members.map((member) => this.members.toPublic(member));
  }

  @Post()
  @ApiOperation({
    summary: '新建健康成员（每家庭最多 8 位；未满 14 周岁需 guardianConfirmed）',
  })
  async create(
    @CurrentFamily() family: FamilyMembership,
    @Body() dto: CreateMemberDto,
    @CurrentUser() user: AuthUser,
    @Req() req: Request,
  ) {
    const member = await this.members.create(family.familyId, dto, {
      userId: user.id,
      ip: req.ip ?? null,
      ua: userAgentOf(req),
    });
    return this.members.toPublic(member);
  }

  @Get(':id')
  @ApiOperation({ summary: '成员详情（仅限当前家庭）' })
  async get(
    @CurrentFamily() family: FamilyMembership,
    @Param('id') id: string,
  ) {
    const member = await this.members.get(family.familyId, BigInt(id));
    return this.members.toPublic(member);
  }

  @Put(':id')
  @ApiOperation({ summary: '编辑成员档案（仅限当前家庭）' })
  async update(
    @CurrentFamily() family: FamilyMembership,
    @Param('id') id: string,
    @Body() dto: UpdateMemberDto,
    @CurrentUser() user: AuthUser,
    @Req() req: Request,
  ) {
    const member = await this.members.update(
      family.familyId,
      BigInt(id),
      dto,
      {
        userId: user.id,
        ip: req.ip ?? null,
        ua: userAgentOf(req),
      },
    );
    return this.members.toPublic(member);
  }

  @Delete(':id')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '删除成员（软删除，写审计日志）' })
  async remove(
    @CurrentFamily() family: FamilyMembership,
    @Param('id') id: string,
    @CurrentUser() user: AuthUser,
    @Req() req: Request,
  ) {
    await this.members.softDelete(family.familyId, BigInt(id), {
      userId: user.id,
      ip: req.ip ?? null,
      ua: userAgentOf(req),
    });
    return { deleted: true };
  }
}

function userAgentOf(req: Request): string | null {
  return typeof req.headers['user-agent'] === 'string'
    ? req.headers['user-agent']
    : null;
}
