import { Transform, Type } from 'class-transformer';
import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import {
  IsBoolean,
  IsIn,
  IsInt,
  IsNumber,
  IsObject,
  IsOptional,
  IsString,
  Length,
  Matches,
  Max,
  MaxLength,
  Min,
  ValidateNested,
} from 'class-validator';

const trimString = ({ value }: { value: unknown }): unknown =>
  typeof value === 'string' ? value.trim() : value;

const emptyStringToNull = ({ value }: { value: unknown }): unknown => {
  if (typeof value !== 'string') return value;
  const trimmed = value.trim();
  return trimmed.length === 0 ? null : trimmed;
};

export class EmergencyContactDto {
  @ApiProperty({ example: '张三', maxLength: 32 })
  @Transform(trimString)
  @IsString()
  @Length(1, 32)
  name: string;

  @ApiProperty({ example: '13800138000', description: '紧急联系人手机号' })
  @Transform(trimString)
  @IsString()
  @Matches(/^1[3-9]\d{9}$/, { message: '紧急联系人手机号格式不正确' })
  phone: string;
}

export class CreateMemberDto {
  @ApiProperty({ example: '王奶奶', maxLength: 32 })
  @Transform(trimString)
  @IsString()
  @Length(1, 32)
  name: string;

  @ApiPropertyOptional({ example: '奶奶', maxLength: 16, description: '称谓' })
  @IsOptional()
  @Transform(trimString)
  @IsString()
  @MaxLength(16)
  relation?: string | null;

  @ApiPropertyOptional({
    example: 2,
    enum: [0, 1, 2],
    description: '0 未知 / 1 男 / 2 女',
  })
  @IsOptional()
  @IsInt()
  @IsIn([0, 1, 2])
  gender?: number | null;

  @ApiPropertyOptional({
    example: '1955-03-08',
    description: '出生日期 YYYY-MM-DD（传 null 或空串可清空）',
  })
  @IsOptional()
  @Transform(emptyStringToNull)
  @IsString()
  @Matches(/^\d{4}-\d{2}-\d{2}$/, { message: '出生日期格式应为 YYYY-MM-DD' })
  birthDate?: string | null;

  @ApiPropertyOptional({
    example: 160.5,
    description: '身高（cm），最多 1 位小数',
  })
  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 1 })
  @Min(10)
  @Max(300)
  heightCm?: number | null;

  @ApiPropertyOptional({
    example: 55.5,
    description: '体重（kg），最多 1 位小数',
  })
  @IsOptional()
  @IsNumber({ maxDecimalPlaces: 1 })
  @Min(0.5)
  @Max(500)
  weightKg?: number | null;

  @ApiPropertyOptional({
    example: 1,
    enum: [0, 1, 2, 3, 4, 5],
    description: '0 未知 / 1 A / 2 B / 3 AB / 4 O / 5 其他',
  })
  @IsOptional()
  @IsInt()
  @IsIn([0, 1, 2, 3, 4, 5])
  bloodType?: number | null;

  @ApiPropertyOptional({ example: false, description: '是否由家人代管' })
  @IsOptional()
  @IsBoolean()
  isManaged?: boolean | null;

  @ApiPropertyOptional({
    type: EmergencyContactDto,
    nullable: true,
    description: '紧急联系人（服务端加密存储；传 null 可清空）',
  })
  @IsOptional()
  @IsObject()
  @ValidateNested()
  @Type(() => EmergencyContactDto)
  emergencyContact?: EmergencyContactDto | null;

  @ApiPropertyOptional({
    example: true,
    description: '儿童（<14 岁）档案创建/改为儿童时必须为 true（监护人确认）',
  })
  @IsOptional()
  @IsBoolean()
  guardianConfirmed?: boolean;
}
