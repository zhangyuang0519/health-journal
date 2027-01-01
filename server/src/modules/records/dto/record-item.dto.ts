import { Transform } from 'class-transformer';
import { ApiPropertyOptional } from '@nestjs/swagger';
import {
  IsNumber,
  IsOptional,
  IsString,
  Length,
  Matches,
  Max,
  Min,
} from 'class-validator';

const emptyStringToNull = ({ value }: { value: unknown }): unknown => {
  if (typeof value !== 'string') return value;
  const trimmed = value.trim();
  return trimmed.length === 0 ? null : trimmed;
};

/** DECIMAL(12,4) 可存范围 */
export const RECORD_ITEM_VALUE_LIMIT = 99999999.9999;

export class RecordItemDto {
  @ApiPropertyOptional({
    example: '12',
    description: '标准指标词典 id（数字字符串）；自定义指标可不传',
  })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Matches(/^\d+$/, { message: 'metricId 必须是数字字符串' })
  metricId?: string | null;

  @ApiPropertyOptional({
    example: '谷丙转氨酶',
    description: '录入原文名称（不传则取 name）',
  })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 128)
  rawName?: string | null;

  @ApiPropertyOptional({
    example: '谷丙转氨酶',
    description: '标准化名称；传了 metricId 时可省略，由词典补齐',
  })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 128)
  name?: string | null;

  @ApiPropertyOptional({ example: '肝功能', maxLength: 32 })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 32)
  category?: string | null;

  @ApiPropertyOptional({
    example: 35.2,
    description: '数值型结果（DECIMAL(12,4)）',
  })
  @IsOptional()
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-RECORD_ITEM_VALUE_LIMIT)
  @Max(RECORD_ITEM_VALUE_LIMIT)
  valueNum?: number | null;

  @ApiPropertyOptional({
    example: '阴性',
    description: '非数值型结果（如「阴性」「+-」）',
  })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 64)
  valueText?: string | null;

  @ApiPropertyOptional({ example: 'U/L', maxLength: 32 })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 32)
  unit?: string | null;

  @ApiPropertyOptional({
    example: 9,
    description: '参考范围下限（报告印刷值优先）',
  })
  @IsOptional()
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-RECORD_ITEM_VALUE_LIMIT)
  @Max(RECORD_ITEM_VALUE_LIMIT)
  refMin?: number | null;

  @ApiPropertyOptional({
    example: 50,
    description: '参考范围上限（报告印刷值优先）',
  })
  @IsOptional()
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-RECORD_ITEM_VALUE_LIMIT)
  @Max(RECORD_ITEM_VALUE_LIMIT)
  refMax?: number | null;

  @ApiPropertyOptional({ example: '9–50', maxLength: 128 })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Length(1, 128)
  refText?: string | null;
}
