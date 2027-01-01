import { Transform, Type } from 'class-transformer';
import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import {
  ArrayMaxSize,
  IsArray,
  IsIn,
  IsInt,
  IsObject,
  IsOptional,
  IsString,
  Length,
  Matches,
  ValidateNested,
} from 'class-validator';
import { RecordItemDto } from './record-item.dto.js';

const trimString = ({ value }: { value: unknown }): unknown =>
  typeof value === 'string' ? value.trim() : value;

const emptyStringToNull = ({ value }: { value: unknown }): unknown => {
  if (typeof value !== 'string') return value;
  const trimmed = value.trim();
  return trimmed.length === 0 ? null : trimmed;
};

export const RECORD_TYPES = [1, 2, 3, 4, 5] as const;
export const RECORD_ITEM_TYPES = [1, 4] as const;
export const MAX_RECORD_ITEMS = 200;

export class CreateRecordDto {
  @ApiProperty({ example: '12', description: '成员 id（数字字符串）' })
  @Transform(trimString)
  @IsString()
  @Matches(/^\d+$/, { message: 'member_id 必须是数字字符串' })
  member_id: string;

  @ApiProperty({
    example: 1,
    enum: [1, 2, 3, 4, 5],
    description: '1 体检报告 / 2 就诊记录 / 3 复诊提醒 / 4 日常测量 / 5 用药记录',
  })
  @IsInt()
  @IsIn([...RECORD_TYPES])
  type: number;

  @ApiPropertyOptional({ example: '2026 年体检', maxLength: 128 })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 128)
  title?: string | null;

  @ApiProperty({
    example: '2026-06-01T09:00:00+08:00',
    description:
      '发生时间（ISO 8601 或 YYYY-MM-DD）；复诊提醒=应复查时间',
  })
  @Transform(trimString)
  @IsString()
  @Length(10, 40)
  occurredAt: string;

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

  @ApiPropertyOptional({
    example: '原发性高血压',
    description: '诊断（医生原文）',
  })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 2000)
  diagnosis?: string | null;

  @ApiPropertyOptional({ example: '遵医嘱服药，两周后复查' })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 2000)
  notes?: string | null;

  @ApiPropertyOptional({
    type: Object,
    description:
      '类型专属字段：就诊 { prescription, fee }；复诊提醒 { remindAt }；用药 { drugName, dose, frequency, startAt, endAt }',
  })
  @IsOptional()
  @IsObject()
  extra?: Record<string, unknown> | null;

  @ApiPropertyOptional({ example: 2, enum: [1, 2], description: '来源：1 拍照识别 / 2 手动（默认 2）' })
  @IsOptional()
  @IsInt()
  @IsIn([1, 2])
  source?: number;

  @ApiPropertyOptional({
    type: [RecordItemDto],
    description: '指标项（仅体检报告 type=1 与日常测量 type=4）',
  })
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(MAX_RECORD_ITEMS)
  @ValidateNested({ each: true })
  @Type(() => RecordItemDto)
  items?: RecordItemDto[];
}
