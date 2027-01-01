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
  Put,
  Query,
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
import { MembersService } from '../members/members.service.js';
import { CreateRecordDto } from './dto/create-record.dto.js';
import { ListRecordsQueryDto } from './dto/list-records-query.dto.js';
import { RecordItemDto } from './dto/record-item.dto.js';
import { UpdateRecordDto } from './dto/update-record.dto.js';
import { RecordsService } from './records.service.js';

@ApiTags('健康记录')
@ApiBearerAuth()
@UseGuards(FamilyAccessGuard)
@Controller('records')
export class RecordsController {
  constructor(
    private readonly records: RecordsService,
    private readonly members: MembersService,
  ) {}

  @Get()
  @ApiOperation({
    summary: '某成员（member_id）的记录列表，可按类型与日期范围过滤',
  })
  async list(
    @CurrentFamily() family: FamilyMembership,
    @Query() query: ListRecordsQueryDto,
  ) {
    const member = await this.members.getForFamily(
      family.familyId,
      BigInt(query.member_id),
    );
    return this.records.listByMember(member.id, query);
  }

  @Post()
  @ApiOperation({
    summary: '新增记录（体检报告 / 就诊 / 复诊提醒 / 日常测量 / 用药，手动来源）',
  })
  async create(
    @CurrentFamily() family: FamilyMembership,
    @CurrentUser() user: AuthUser,
    @Body() dto: CreateRecordDto,
  ) {
    const member = await this.members.getForFamily(
      family.familyId,
      BigInt(dto.member_id),
    );
    const record = await this.records.create(member, user.id, dto);
    return this.records.toPublicRecord(record);
  }

  @Get(':recordId')
  @ApiOperation({ summary: '记录详情（含指标项，仅限当前家庭）' })
  async get(
    @CurrentFamily() family: FamilyMembership,
    @Param('recordId') recordId: string,
  ) {
    const record = await this.records.getOwned(
      family.familyId,
      parseId(recordId),
    );
    return this.records.toPublicRecord(record);
  }

  @Put(':recordId')
  @ApiOperation({
    summary: '编辑记录（传入 items 时整体替换指标项，仅限当前家庭）',
  })
  async update(
    @CurrentFamily() family: FamilyMembership,
    @Param('recordId') recordId: string,
    @Body() dto: UpdateRecordDto,
  ) {
    const record = await this.records.update(
      family.familyId,
      parseId(recordId),
      dto,
    );
    return this.records.toPublicRecord(record);
  }

  @Delete(':recordId')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '删除记录（软删除，写审计日志）' })
  async remove(
    @CurrentFamily() family: FamilyMembership,
    @Param('recordId') recordId: string,
    @CurrentUser() user: AuthUser,
    @Req() req: Request,
  ) {
    await this.records.softDelete(family.familyId, parseId(recordId), {
      userId: user.id,
      ip: req.ip ?? null,
      ua: userAgentOf(req),
    });
    return { deleted: true };
  }

  @Post(':recordId/items')
  @ApiOperation({ summary: '向体检报告 / 日常测量记录追加一条指标项' })
  async addItem(
    @CurrentFamily() family: FamilyMembership,
    @Param('recordId') recordId: string,
    @Body() dto: RecordItemDto,
  ) {
    const item = await this.records.addItem(
      family.familyId,
      parseId(recordId),
      dto,
    );
    return this.records.toPublicItem(item);
  }

  @Post(':recordId/confirm')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '确认记录（识别结果经用户确认后调用，手动记录已确认）' })
  async confirm(
    @CurrentFamily() family: FamilyMembership,
    @Param('recordId') recordId: string,
  ) {
    const record = await this.records.confirm(
      family.familyId,
      parseId(recordId),
    );
    return this.records.toPublicRecord(record);
  }
}

function parseId(raw: string): bigint {
  if (!/^\d+$/.test(raw)) {
    throw new NotFoundException({
      code: 'RECORD_NOT_FOUND',
      message: '记录不存在',
    });
  }
  return BigInt(raw);
}

function userAgentOf(req: Request): string | null {
  return typeof req.headers['user-agent'] === 'string'
    ? req.headers['user-agent']
    : null;
}
