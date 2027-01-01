import { Transform, Type } from 'class-transformer';
import { ApiPropertyOptional } from '@nestjs/swagger';
import {
  ArrayMaxSize,
  IsArray,
  IsObject,
  IsOptional,
  IsString,
  Length,
  ValidateNested,
} from 'class-validator';
import { MAX_RECORD_ITEMS } from './create-record.dto.js';
import { RecordItemDto } from './record-item.dto.js';

const trimString = ({ value }: { value: unknown }): unknown =>
  typeof value === 'string' ? value.trim() : value;

const emptyStringToNull = ({ value }: { value: unknown }): unknown => {
  if (typeof value !== 'string') return value;
  const trimmed = value.trim();
  return trimmed.length === 0 ? null : trimmed;
};

/** 编辑记录：member_id 与 type 不可变更，只允许改以下字段 */
export class UpdateRecordDto {
  @ApiPropertyOptional({ example: '2026 年体检', maxLength: 128 })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 128)
  title?: string | null;

  @ApiPropertyOptional({
    example: '2026-06-01T09:00:00+08:00',
    description: '发生时间（ISO 8601 或 YYYY-MM-DD）',
  })
  @IsOptional()
  @Transform(trimString)
  @IsString()
  @Length(10, 40)
  occurredAt?: string;

  @ApiPropertyOptional({ example: '市第一人民医院', maxLength: 128 })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 128)
  facility?: string | null;

  @ApiPropertyOptional({ example: '心内科', maxLength: 64 })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 64)
  department?: string | null;

  @ApiPropertyOptional({ example: '李医生', maxLength: 64 })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 64)
  doctor?: string | null;

  @ApiPropertyOptional({ description: '诊断（医生原文）' })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 2000)
  diagnosis?: string | null;

  @ApiPropertyOptional()
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 2000)
  notes?: string | null;

  @ApiPropertyOptional({ type: Object })
  @IsOptional()
  @IsObject()
  extra?: Record<string, unknown> | null;

  @ApiPropertyOptional({
    type: [RecordItemDto],
    description: '传入时整体替换该记录的指标项（仅体检报告 / 日常测量）',
  })
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(MAX_RECORD_ITEMS)
  @ValidateNested({ each: true })
  @Type(() => RecordItemDto)
  items?: RecordItemDto[];
}
