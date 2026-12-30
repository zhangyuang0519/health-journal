import { Body, Controller, HttpCode, HttpStatus, Post } from '@nestjs/common';
import { ApiOperation, ApiTags } from '@nestjs/swagger';
import { Public } from '../../common/decorators/public.decorator.js';
import { AuthService } from './auth.service.js';
import { RefreshTokenDto } from './dto/refresh-token.dto.js';
import { SendSmsDto } from './dto/send-sms.dto.js';
import { VerifySmsDto } from './dto/verify-sms.dto.js';

@ApiTags('认证')
@Controller('auth')
export class AuthController {
  constructor(private readonly auth: AuthService) {}

  @Public()
  @Post('sms/send')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({
    summary: '发送短信验证码',
    description: '开发环境(mock)不真实发送,固定验证码见 SMS_DEV_CODE,并在响应 devCode 中返回',
  })
  sendSms(@Body() dto: SendSmsDto) {
    return this.auth.sendSmsCode(dto.phone);
  }

  @Public()
  @Post('sms/verify')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '校验验证码并登录（未注册则自动注册）' })
  verifySms(@Body() dto: VerifySmsDto) {
    return this.auth.verifySmsCode(dto.phone, dto.code);
  }

  @Public()
  @Post('refresh')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '刷新令牌（旧 refreshToken 轮换作废）' })
  refresh(@Body() dto: RefreshTokenDto) {
    return this.auth.refresh(dto.refreshToken);
  }

  @Public()
  @Post('logout')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({ summary: '退出登录（作废 refreshToken）' })
  logout(@Body() dto: RefreshTokenDto) {
    return this.auth.logout(dto.refreshToken);
  }
}
