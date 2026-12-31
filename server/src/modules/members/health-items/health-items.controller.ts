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
} from '../../../common/decorators/current-user.decorator.js';
import { CurrentFamily } from '../../../common/decorators/current-family.decorator.js';
import { FamilyAccessGuard } from '../../../common/guards/family-access.guard.js';
import type { FamilyMembership } from '../../family/family.service.js';
import { MembersService } from '../members.service.js';
import { CreateHealthItemDto } from './dto/create-health-item.dto.js';
import { UpdateHealthItemDto } from './dto/update-health-item.dto.js';
import { HealthItemsService } from './health-items.service.js';

@ApiTags('健康档案项')
@ApiBearerAuth()
@UseGuards(FamilyAccessGuard)
@Controller('members/:id/health-items')
export class HealthItemsController {
  constructor(
    private readonly healthItems: HealthItemsService,
    private readonly members: MembersService,
  ) {}

  @Get()
  @ApiOperation({ summary: '某成员的健康档案项列表（仅限当前家庭）' })
  async list(
    @CurrentFamily() family: FamilyMembership,
    @Param('id') memberId: string,
  ) {
    const member = await this.members.get(family.familyId, BigInt(memberId));
    const items = await this.healthItems.list(member.id);
    return items.map((item) => this.healthItems.toPublic(item));
  }

  @Post()
  @ApiOperation({ summary: '新增健康档案项（过敏/慢病/用药/手术/疫苗/家族史）' })
  async create(
    @CurrentFamily() family: FamilyMembership,
    @Param('id') memberId: string,
    @Body() dto: CreateHealthItemDto,
  ) {
    const member = await this.members.get(family.familyId, BigInt(memberId));
    const item = await this.healthItems.create(member.id, dto);
    return this.healthItems.toPublic(item);
  }

  @Put(':iid')
  @ApiOperation({ summary: '编辑健康档案项（仅限当前家庭与所属成员）' })
  async update(
    @CurrentFamily() family: FamilyMembership,
    @Param('id') memberId: string,
    @Param('iid') itemId: string,
    @Body() dto: UpdateHealthItemDto,
  ) {
    const member = await this.members.get(family.familyId, BigInt(memberId));
    const item = await this.healthItems.update(
      member.id,
      BigInt(itemId),
      dto,
    );
    return this.healthItems.toPublic(item);
  }

  @Delete(':iid')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '删除健康档案项（软删除，写审计日志）' })
  async remove(
    @CurrentFamily() family: FamilyMembership,
    @Param('id') memberId: string,
    @Param('iid') itemId: string,
    @CurrentUser() user: AuthUser,
    @Req() req: Request,
  ) {
    const member = await this.members.get(family.familyId, BigInt(memberId));
    await this.healthItems.softDelete(member.id, BigInt(itemId), {
      userId: user.id,
      ip: req.ip ?? null,
      ua: typeof req.headers['user-agent'] === 'string'
        ? req.headers['user-agent']
        : null,
    });
    return { deleted: true };
  }
}
