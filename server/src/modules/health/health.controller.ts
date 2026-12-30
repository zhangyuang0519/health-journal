import {
  Controller,
  Get,
  ServiceUnavailableException,
} from '@nestjs/common';
import { ApiOperation, ApiTags } from '@nestjs/swagger';
import { Public } from '../../common/decorators/public.decorator.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { RedisService } from '../redis/redis.service.js';

@ApiTags('健康检查')
@Controller('health')
export class HealthController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly redis: RedisService,
  ) {}

  @Public()
  @Get()
  @ApiOperation({ summary: '健康检查：返回数据库与 Redis 状态' })
  async check() {
    let db = 'up';
    let cache = 'up';

    try {
      await this.prisma.$queryRaw`SELECT 1`;
    } catch {
      db = 'down';
    }
    try {
      await this.redis.ping();
    } catch {
      cache = 'down';
    }

    if (db !== 'up' || cache !== 'up') {
      throw new ServiceUnavailableException({
        code: 'HEALTH_DEGRADED',
        message: '服务依赖异常',
        detail: { db, redis: cache },
      });
    }

    return { status: 'ok', db, redis: cache, time: new Date().toISOString() };
  }
}
