import type { ConfigService } from '@nestjs/config';
import { CryptoService } from './crypto.service.js';

function makeService(): CryptoService {
  const values: Record<string, string> = {
    PII_ENCRYPTION_KEY: 'a'.repeat(64),
    PHONE_HASH_SECRET: 'test-phone-hash-secret',
  };
  const config = {
    get: (key: string) => values[key],
  } as unknown as ConfigService;
  return new CryptoService(config);
}

describe('CryptoService', () => {
  const svc = makeService();

  it('encrypt / decrypt 往返一致', () => {
    const enc = svc.encrypt('13800138000');
    expect(enc).not.toContain('13800138000');
    expect(svc.decrypt(enc)).toBe('13800138000');
  });

  it('每次加密结果不同（随机 IV）', () => {
    expect(svc.encrypt('abc')).not.toBe(svc.encrypt('abc'));
  });

  it('密文被篡改时解密失败', () => {
    const enc = svc.encrypt('hello');
    const tampered = enc.slice(0, -4) + 'AAAA';
    expect(() => svc.decrypt(tampered)).toThrow();
  });

  it('hmac 确定性且区分不同输入', () => {
    expect(svc.hmac('phone:13800138000')).toBe(svc.hmac('phone:13800138000'));
    expect(svc.hmac('phone:13800138000')).not.toBe(svc.hmac('phone:13800138001'));
  });
});
