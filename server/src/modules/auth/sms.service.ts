import {
  BadRequestException,
  HttpException,
  HttpStatus,
  Injectable,
  Logger,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { randomInt } from 'node:crypto';
import { CryptoService } from '../../common/crypto/crypto.service.js';
import { RedisService } from '../redis/redis.service.js';

const CODE_TTL_SECONDS = 5 * 60; // 验证码 5 分钟有效
const COOLDOWN_SECONDS = 60; // 同一手机号 1 次/分钟
const DAILY_LIMIT = 10; // 同一手机号 10 次/天
const MAX_ATTEMPTS = 5; // 错误 5 次锁定
const LOCK_SECONDS = 15 * 60;

export interface SendSmsResult {
  sent: true;
  cooldownSeconds: number;
  /** 仅开发环境（mock）返回，方便 Swagger 调试 */
  devCode?: string;
}

@Injectable()
export class SmsService {
  private readonly logger = new Logger(SmsService.name);
  private readonly provider: string;
  private readonly devCode: string;

  constructor(
    config: ConfigService,
    private readonly redis: RedisService,
    private readonly crypto: CryptoService,
  ) {
    this.provider = config.get<string>('SMS_PROVIDER') ?? 'mock';
    this.devCode = config.get<string>('SMS_DEV_CODE') ?? '123456';
  }

  private get isMock(): boolean {
    return this.provider === 'mock';
  }

  private phoneKey(phone: string): string {
    return this.crypto.hmac(`phone:${phone}`);
  }

  async send(phone: string): Promise<SendSmsResult> {
    const key = this.phoneKey(phone);
    const { client } = this.redis;

    // 同手机号 1 次/分钟
    const cooldownKey = `sms:cooldown:${key}`;
    const acquired = await client.set(cooldownKey, '1', 'EX', COOLDOWN_SECONDS, 'NX');
    if (acquired !== 'OK') {
      throw new HttpException(
        { code: 'AUTH_SMS_TOO_FREQUENT', message: '验证码发送太频繁,请稍后再试' },
        HttpStatus.TOO_MANY_REQUESTS,
      );
    }

    // 同手机号 10 次/天(按北京时间自然日)
    const dailyKey = `sms:daily:${key}:${this.dateKey()}`;
    const count = await client.incr(dailyKey);
    if (count === 1) {
      await client.expire(dailyKey, 24 * 60 * 60);
    }
    if (count > DAILY_LIMIT) {
      await client.del(cooldownKey);
      throw new HttpException(
        { code: 'AUTH_SMS_DAILY_LIMIT', message: '今日验证码发送次数已达上限,请明天再试' },
        HttpStatus.TOO_MANY_REQUESTS,
      );
    }

    const code = this.isMock
      ? this.devCode
      : randomInt(0, 1_000_000).toString().padStart(6, '0');
    await client.set(`sms:code:${key}`, code, 'EX', CODE_TTL_SECONDS);
    await client.del(`sms:attempts:${key}`);

    if (this.isMock) {
      this.logger.debug(`[SMS mock] 验证码已生成: ${code}`);
      return { sent: true, cooldownSeconds: COOLDOWN_SECONDS, devCode: code };
    }

    // TODO(接入短信服务商时实现):调用阿里云短信发送真实短信
    throw new Error(
      '短信服务商尚未接入:请将 SMS_PROVIDER 设为 mock,或实现真实短信发送',
    );
  }

  /** 校验验证码;通过后清除验证码与错误计数 */
  async verify(phone: string, code: string): Promise<void> {
    const key = this.phoneKey(phone);
    const { client } = this.redis;

    if (await client.exists(`sms:locked:${key}`)) {
      throw new HttpException(
        { code: 'AUTH_SMS_LOCKED', message: '验证码错误次数过多,请 15 分钟后再试' },
        HttpStatus.TOO_MANY_REQUESTS,
      );
    }

    const stored = await client.get(`sms:code:${key}`);
    if (!stored) {
      throw new BadRequestException({
        code: 'AUTH_SMS_CODE_EXPIRED',
        message: '验证码已过期,请重新获取',
      });
    }

    if (stored !== code) {
      const attempts = await client.incr(`sms:attempts:${key}`);
      if (attempts === 1) {
        await client.expire(`sms:attempts:${key}`, LOCK_SECONDS);
      }
      if (attempts >= MAX_ATTEMPTS) {
        await client.set(`sms:locked:${key}`, '1', 'EX', LOCK_SECONDS);
        await client.del(`sms:code:${key}`);
        throw new HttpException(
          { code: 'AUTH_SMS_LOCKED', message: '验证码错误次数过多,请 15 分钟后再试' },
          HttpStatus.TOO_MANY_REQUESTS,
        );
      }
      throw new BadRequestException({
        code: 'AUTH_SMS_CODE_INVALID',
        message: '验证码错误',
      });
    }

    await client.del(`sms:code:${key}`, `sms:attempts:${key}`);
  }

  private dateKey(): string {
    return new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai' }).format(
      new Date(),
    );
  }
}
