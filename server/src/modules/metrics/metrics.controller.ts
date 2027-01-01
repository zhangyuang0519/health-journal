import { Controller, Get, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { SearchMetricsQueryDto } from './dto/search-metrics-query.dto.js';
import { MetricsService } from './metrics.service.js';

@ApiTags('指标词典')
@ApiBearerAuth()
@Controller('metrics')
export class MetricsController {
  constructor(private readonly metrics: MetricsService) {}

  @Get()
  @ApiOperation({
    summary: '搜索标准指标词典（录入体检指标 / 日常测量时选择指标）',
  })
  async search(@Query() query: SearchMetricsQueryDto) {
    return this.metrics.search(query.q, query.limit);
  }
}
