import { Type } from 'class-transformer';
import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import {
  IsIn,
  IsInt,
  IsOptional,
  IsString,
  Matches,
} from 'class-validator';
import { RECORD_TYPES } from './create-record.dto.js';

export class ListRecordsQueryDto {
  @ApiProperty({ example: '12', description: '成员 id（数字字符串）' })
  @IsString()
  @Matches(/^\d+$/, { message: 'member_id 必须是数字字符串' })
  member_id: string;

  @ApiPropertyOptional({
    example: 1,
    enum: [1, 2, 3, 4, 5],
    description: '按记录类型过滤',
  })
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @IsIn([...RECORD_TYPES])
  type?: number;

  @ApiPropertyOptional({
    example: '2026-01-01',
    description: '起始日期 YYYY-MM-DD（含当天，北京时间）',
  })
  @IsOptional()
  @Matches(/^\d{4}-\d{2}-\d{2}$/, { message: 'from 格式应为 YYYY-MM-DD' })
  from?: string;

  @ApiPropertyOptional({
    example: '2026-12-31',
    description: '结束日期 YYYY-MM-DD（含当天，北京时间）',
  })
  @IsOptional()
  @Matches(/^\d{4}-\d{2}-\d{2}$/, { message: 'to 格式应为 YYYY-MM-DD' })
  to?: string;
}
