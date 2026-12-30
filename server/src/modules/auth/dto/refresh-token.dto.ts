import { ApiProperty } from '@nestjs/swagger';
import { IsNotEmpty, IsString } from 'class-validator';

export class RefreshTokenDto {
  @ApiProperty({ description: '登录 / 刷新接口返回的 refreshToken' })
  @IsString()
  @IsNotEmpty()
  refreshToken: string;
}
