import { Transform } from 'class-transformer';
import { ApiProperty } from '@nestjs/swagger';
import { IsString, Matches } from 'class-validator';

export class SetCurrentMemberDto {
  @ApiProperty({ example: '12', description: '成员 id（数字字符串）' })
  @Transform(({ value }) =>
    typeof value === 'number' ? String(value) : (value as unknown),
  )
  @IsString()
  @Matches(/^\d+$/, { message: 'memberId 必须是数字字符串' })
  memberId: string;
}
