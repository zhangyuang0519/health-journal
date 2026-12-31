import { Transform } from 'class-transformer';
import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import {
  IsIn,
  IsInt,
  IsObject,
  IsOptional,
  IsString,
  Length,
  Matches,
} from 'class-validator';

const trimString = ({ value }: { value: unknown }): unknown =>
  typeof value === 'string' ? value.trim() : value;

const emptyStringToNull = ({ value }: { value: unknown }): unknown => {
  if (typeof value !== 'string') return value;
  const trimmed = value.trim();
  return trimmed.length === 0 ? null : trimmed;
};

export class CreateHealthItemDto {
  @ApiProperty({
    example: 1,
    enum: [1, 2, 3, 4, 5, 6],
    description:
      '1 过敏史 / 2 慢性病 / 3 长期用药 / 4 手术史 / 5 疫苗 / 6 家族史',
  })
  @IsInt()
  @IsIn([1, 2, 3, 4, 5, 6])
  type: number;

  @ApiProperty({ example: '青霉素', maxLength: 128 })
  @Transform(trimString)
  @IsString()
  @Length(1, 128)
  name: string;

  @ApiPropertyOptional({
    type: Object,
    description:
      '结构化详情（如 { reaction, dose, frequency, hospital, relation, note }）',
  })
  @IsOptional()
  @IsObject()
  detail?: Record<string, unknown> | null;

  @ApiPropertyOptional({
    example: 1,
    enum: [0, 1],
    description: '1 有效 / 0 已结束或停用',
  })
  @IsOptional()
  @IsInt()
  @IsIn([0, 1])
  status?: number | null;

  @ApiPropertyOptional({
    example: '2020-05-01',
    description: '发生/记录日期 YYYY-MM-DD（传 null 或空串可清空）',
  })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Matches(/^\d{4}-\d{2}-\d{2}$/, { message: '日期格式应为 YYYY-MM-DD' })
  notedAt?: string | null;
}
