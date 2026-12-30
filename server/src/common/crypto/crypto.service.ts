import { Injectable } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import {
  createCipheriv,
  createDecipheriv,
  createHmac,
  randomBytes,
} from 'node:crypto';

const IV_LENGTH = 12;
const TAG_LENGTH = 16;

/**
 * 敏感字段加密（设计文档 4.7）：
 * - encrypt/decrypt：AES-256-GCM，输出 base64(iv12 + tag16 + ciphertext)
 * - hmac：HMAC-SHA256，用于手机号等字段的不可逆查找（phone_hash）
 */
@Injectable()
export class CryptoService {
  private readonly key: Buffer;
  private readonly hashSecret: string;

  constructor(config: ConfigService) {
    const raw = config.get<string>('PII_ENCRYPTION_KEY') ?? '';
    this.key = /^[0-9a-fA-F]{64}$/.test(raw)
      ? Buffer.from(raw, 'hex')
      : Buffer.from(raw, 'base64');
    if (this.key.length !== 32) {
      throw new Error(
        'PII_ENCRYPTION_KEY 必须是 32 字节（64 位 hex 或 base64）',
      );
    }

    this.hashSecret = config.get<string>('PHONE_HASH_SECRET') ?? '';
    if (!this.hashSecret) {
      throw new Error('PHONE_HASH_SECRET 不能为空');
    }
  }

  encrypt(plain: string): string {
    const iv = randomBytes(IV_LENGTH);
    const cipher = createCipheriv('aes-256-gcm', this.key, iv);
    const ct = Buffer.concat([cipher.update(plain, 'utf8'), cipher.final()]);
    const tag = cipher.getAuthTag();
    return Buffer.concat([iv, tag, ct]).toString('base64');
  }

  decrypt(payload: string): string {
    const buf = Buffer.from(payload, 'base64');
    const iv = buf.subarray(0, IV_LENGTH);
    const tag = buf.subarray(IV_LENGTH, IV_LENGTH + TAG_LENGTH);
    const ct = buf.subarray(IV_LENGTH + TAG_LENGTH);
    const decipher = createDecipheriv('aes-256-gcm', this.key, iv);
    decipher.setAuthTag(tag);
    return Buffer.concat([decipher.update(ct), decipher.final()]).toString(
      'utf8',
    );
  }

  hmac(value: string): string {
    return createHmac('sha256', this.hashSecret).update(value).digest('hex');
  }
}
