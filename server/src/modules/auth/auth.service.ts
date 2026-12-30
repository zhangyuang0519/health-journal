import { Injectable } from '@nestjs/common';
import { UsersService } from '../users/users.service.js';
import { SmsService, type SendSmsResult } from './sms.service.js';
import { TokenService, type TokenPair } from './token.service.js';

@Injectable()
export class AuthService {
  constructor(
    private readonly sms: SmsService,
    private readonly tokens: TokenService,
    private readonly users: UsersService,
  ) {}

  sendSmsCode(phone: string): Promise<SendSmsResult> {
    return this.sms.send(phone);
  }

  /** 验证码通过即登录;未注册则自动注册 */
  async verifySmsCode(phone: string, code: string) {
    await this.sms.verify(phone, code);
    const { user, isNew } = await this.users.findOrCreateByPhone(phone);
    const tokens: TokenPair = await this.tokens.issue(user.id);
    return { ...tokens, isNewUser: isNew, user: this.users.toPublic(user) };
  }

  refresh(refreshToken: string): Promise<TokenPair> {
    return this.tokens.rotate(refreshToken);
  }

  logout(refreshToken: string): Promise<void> {
    return this.tokens.revoke(refreshToken);
  }
}
