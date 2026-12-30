import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';

describe('Health / Auth (e2e)', () => {
  let app: INestApplication;

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({
      imports: [AppModule],
    }).compile();
    app = moduleRef.createNestApplication();
    app.useGlobalPipes(
      new ValidationPipe({
        whitelist: true,
        transform: true,
        forbidNonWhitelisted: true,
      }),
    );
    await app.init();
  });

  afterAll(async () => {
    await app.close();
  });

  it('GET /health 返回 200 且 db/redis 均为 up', async () => {
    const res = await request(app.getHttpServer()).get('/health').expect(200);
    expect(res.body.code).toBe('OK');
    expect(res.body.data.status).toBe('ok');
    expect(res.body.data.db).toBe('up');
    expect(res.body.data.redis).toBe('up');
  });

  it('GET /me 不带 token 返回 401 AUTH_UNAUTHORIZED', async () => {
    const res = await request(app.getHttpServer()).get('/me').expect(401);
    expect(res.body.code).toBe('AUTH_UNAUTHORIZED');
  });

  it('GET /me 带非法 token 返回 401', async () => {
    await request(app.getHttpServer())
      .get('/me')
      .set('Authorization', 'Bearer not-a-real-token')
      .expect(401);
  });

  it('手机号 + 验证码登录全流程（注册、/me、refresh 轮换、logout）', async () => {
    const phone = `139${String(Date.now()).slice(-8)}`;

    const send = await request(app.getHttpServer())
      .post('/auth/sms/send')
      .send({ phone })
      .expect(200);
    expect(send.body.code).toBe('OK');
    const code: string = send.body.data.devCode;
    expect(code).toMatch(/^\d{6}$/);

    const verify = await request(app.getHttpServer())
      .post('/auth/sms/verify')
      .send({ phone, code })
      .expect(200);
    const { accessToken, refreshToken, user, isNewUser } = verify.body.data;
    expect(isNewUser).toBe(true);
    expect(user.id).toBeDefined();

    const me = await request(app.getHttpServer())
      .get('/me')
      .set('Authorization', `Bearer ${accessToken}`)
      .expect(200);
    expect(me.body.data.id).toBe(user.id);

    const refreshed = await request(app.getHttpServer())
      .post('/auth/refresh')
      .send({ refreshToken })
      .expect(200);
    const newRefresh: string = refreshed.body.data.refreshToken;
    expect(refreshed.body.data.accessToken).toBeDefined();

    // 旧 refreshToken 轮换后立即失效
    await request(app.getHttpServer())
      .post('/auth/refresh')
      .send({ refreshToken })
      .expect(401);

    // 退出登录后 refreshToken 失效
    await request(app.getHttpServer())
      .post('/auth/logout')
      .send({ refreshToken: newRefresh })
      .expect(200);
    await request(app.getHttpServer())
      .post('/auth/refresh')
      .send({ refreshToken: newRefresh })
      .expect(401);
  });

  it('验证码错误返回 400 AUTH_SMS_CODE_INVALID', async () => {
    const phone = `137${String(Date.now()).slice(-8)}`;
    await request(app.getHttpServer())
      .post('/auth/sms/send')
      .send({ phone })
      .expect(200);
    const res = await request(app.getHttpServer())
      .post('/auth/sms/verify')
      .send({ phone, code: '000000' })
      .expect(400);
    expect(res.body.code).toBe('AUTH_SMS_CODE_INVALID');
  });
});
