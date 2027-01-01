import { Transform } from 'class-transformer';
import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import {
  IsInt,
  IsOptional,
  IsString,
  Length,
  Matches,
  Min,
} from 'class-validator';

const trimString = ({ value }: { value: unknown }): unknown =>
  typeof value === 'string' ? value.trim() : value;

export class CreateUploadTicketDto {
  @ApiProperty({ example: '12', description: '成员 id（数字字符串）' })
  @Transform(trimString)
  @IsString()
  @Matches(/^\d+$/, { message: 'member_id 必须是数字字符串' })
  member_id: string;

  @ApiProperty({
    example: 'report.pdf',
    maxLength: 255,
    description: '文件名（用于判断扩展名与存储键后缀）',
  })
  @Transform(trimString)
  @IsString()
  @Length(1, 255)
  file_name: string;

  @ApiPropertyOptional({
    example: 'application/pdf',
    description: '文件 MIME；不传则按文件扩展名推断',
  })
  @IsOptional()
  @Transform(trimString)
  @IsString()
  @Length(1, 128)
  mime?: string | null;

  @ApiPropertyOptional({
    example: 102400,
    description: '文件大小（字节），超过 10MB 会被拒绝',
  })
  @IsOptional()
  @IsInt()
  @Min(1)
  size_bytes?: number | null;
}
