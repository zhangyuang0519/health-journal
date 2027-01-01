import {
  Body,
  Controller,
  Get,
  NotFoundException,
  Param,
  Post,
  UseGuards,
} from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { CurrentFamily } from '../../common/decorators/current-family.decorator.js';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import type { FamilyMembership } from '../family/family.service.js';
import { MembersService } from '../members/members.service.js';
import { CreateOcrTaskDto } from './dto/create-ocr-task.dto.js';
import { OcrService } from './ocr.service.js';

@ApiTags('识别任务')
@ApiBearerAuth()
@UseGuards(FamilyAccessGuard)
@Controller('ocr/tasks')
export class OcrController {
  constructor(
    private readonly ocr: OcrService,
    private readonly members: MembersService,
  ) {}

  @Post()
  @ApiOperation({
    summary: '创建识别任务（file_ids + member_id + record_type），入队后立即返回任务',
  })
  async create(
    @CurrentFamily() family: FamilyMembership,
    @Body() dto: CreateOcrTaskDto,
  ) {
    const member = await this.members.getForFamily(
      family.familyId,
      BigInt(dto.member_id),
    );
    return this.ocr.createTask(family.familyId, member, dto);
  }

  @Get(':taskId')
  @ApiOperation({
    summary: '查询识别任务状态与结构化结果（客户端轮询，60 秒内完成）',
  })
  async get(
    @CurrentFamily() family: FamilyMembership,
    @Param('taskId') taskId: string,
  ) {
    return this.ocr.getTask(family.familyId, parseTaskId(taskId));
  }
}

function parseTaskId(raw: string): bigint {
  if (!/^\d+$/.test(raw)) {
    throw new NotFoundException({
      code: 'OCR_TASK_NOT_FOUND',
      message: '识别任务不存在',
    });
  }
  return BigInt(raw);
}
