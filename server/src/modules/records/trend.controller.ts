import { Controller, Get, Param, UseGuards } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { CurrentFamily } from '../../common/decorators/current-family.decorator.js';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import type { FamilyMembership } from '../family/family.service.js';
import { MembersService } from '../members/members.service.js';
import { TrendService } from './trend.service.js';

@ApiTags('趋势')
@ApiBearerAuth()
@UseGuards(FamilyAccessGuard)
@Controller('members/:id/metrics')
export class TrendController {
  constructor(
    private readonly trends: TrendService,
    private readonly members: MembersService,
  ) {}

  @Get('trends')
  @ApiOperation({
    summary: '某成员有数据的可画趋势指标列表（仅当前家庭）',
  })
  async listMetrics(
    @CurrentFamily() family: FamilyMembership,
    @Param('id') memberId: string,
  ) {
    const member = await this.members.get(family.familyId, BigInt(memberId));
    return this.trends.listMetrics(member.id);
  }

  @Get(':code/series')
  @ApiOperation({
    summary: '某成员某指标的时间序列（单位统一、按时间升序、带参考区间）',
  })
  async series(
    @CurrentFamily() family: FamilyMembership,
    @Param('id') memberId: string,
    @Param('code') code: string,
  ) {
    const member = await this.members.get(family.familyId, BigInt(memberId));
    return this.trends.getSeries(member, code);
  }
}
