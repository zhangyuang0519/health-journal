import { Transform } from 'class-transformer';
import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { IsOptional, IsString, Matches, MaxLength } from 'class-validator';

export class CreateConversationDto {
  @ApiProperty({ example: '12', description: '成员 id（数字字符串）' })
  @IsString()
  @Matches(/^\d+$/, { message: 'member_id 必须是数字字符串' })
  member_id: string;

  @ApiPropertyOptional({ example: '最近血压', maxLength: 128 })
  @IsOptional()
  @Transform(({ value }: { value: unknown }) =>
    typeof value === 'string' ? value.trim() : value,
  )
  @IsString()
  @MaxLength(128)
  title?: string;
}
