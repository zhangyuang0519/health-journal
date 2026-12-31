import { Transform } from 'class-transformer';
import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import {
  IsBoolean,
  IsIn,
  IsInt,
  IsOptional,
  IsString,
  Length,
  MaxLength,
} from 'class-validator';

const trimString = ({ value }: { value: unknown }): unknown =>
  typeof value === 'string' ? value.trim() : value;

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
  relation?: string;

  @ApiPropertyOptional({
    example: 2,
    enum: [0, 1, 2],
    description: '0 未知 / 1 男 / 2 女',
  })
  @IsOptional()
  @IsInt()
  @IsIn([0, 1, 2])
  gender?: number;

  @ApiPropertyOptional({ example: false, description: '是否由家人代管' })
  @IsOptional()
  @IsBoolean()
  isManaged?: boolean;
}
