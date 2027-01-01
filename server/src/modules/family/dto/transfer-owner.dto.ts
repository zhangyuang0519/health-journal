import { ApiProperty } from '@nestjs/swagger';
import { IsString, Matches } from 'class-validator';

export class TransferOwnerDto {
  @ApiProperty({ example: '12', description: '新所有者账号 id（须为同家庭成员）' })
  @IsString()
  @Matches(/^\d+$/, { message: '账号 id 格式不正确' })
  userId: string;
}
