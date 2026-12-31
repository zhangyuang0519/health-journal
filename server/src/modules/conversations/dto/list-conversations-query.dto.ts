import { ApiProperty } from '@nestjs/swagger';
import { IsString, Matches } from 'class-validator';

export class ListConversationsQueryDto {
  @ApiProperty({ example: '12', description: '成员 id（数字字符串）' })
  @IsString()
  @Matches(/^\d+$/, { message: 'member_id 必须是数字字符串' })
  member_id: string;
}
