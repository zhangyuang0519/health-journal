import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { PrismaService } from '../src/modules/prisma/prisma.service.js';

function uniquePhone(): string {
  const suffix = `${Date.now()}${Math.floor(Math.random() * 1000)}`.slice(-8);
  return `137${suffix}`;
}

describe('Health items (e2e)', () => {
  let app: INestApplication;
  let prisma: PrismaService;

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
    prisma = app.get(PrismaService);
  });

  afterAll(async () => {
    await app.close();
  });

  async function login() {
    const phone = uniquePhone();
    const send = await request(app.getHttpServer())
      .post('/auth/sms/send')
      .send({ phone })
      .expect(200);
    const verify = await request(app.getHttpServer())
      .post('/auth/sms/verify')
      .send({ phone, code: send.body.data.devCode })
      .expect(200);
    return {
      accessToken: verify.body.data.accessToken as string,
      userId: verify.body.data.user.id as string,
    };
  }

  function auth(token: string) {
    return { Authorization: `Bearer ${token}` };
  }

  async function createMember(token: string, name: string) {
    const res = await request(app.getHttpServer())
      .post('/members')
      .set(auth(token))
      .send({ name })
      .expect(201);
    return res.body.data as { id: string; name: string };
  }

  it('所有健康档案项接口未登录返回 401 AUTH_UNAUTHORIZED', async () => {
    const server = app.getHttpServer();
    const cases: Array<[string, string, Record<string, unknown>?]> = [
      ['get', '/members/1/health-items'],
      ['post', '/members/1/health-items', { type: 1, name: '青霉素' }],
      ['put', '/members/1/health-items/1', { name: '头孢' }],
      ['delete', '/members/1/health-items/1'],
    ];
    for (const [method, path, body] of cases) {
      const req = (
        request(server) as unknown as {
          [key: string]: (url: string) => request.Test;
        }
      )[method](path);
      const res = await (body ? req.send(body) : req).expect(401);
      expect(res.body.code).toBe('AUTH_UNAUTHORIZED');
    }
  });

  it('健康档案项增删改查与结构化 detail 入库', async () => {
    const server = app.getHttpServer();
    const { accessToken, userId } = await login();
    const member = await createMember(accessToken, '王奶奶');

    const empty = await request(server)
      .get(`/members/${member.id}/health-items`)
      .set(auth(accessToken))
      .expect(200);
    expect(empty.body).toEqual({ code: 'OK', data: [] });

    const allergy = await request(server)
      .post(`/members/${member.id}/health-items`)
      .set(auth(accessToken))
      .send({
        type: 1,
        name: '青霉素',
        detail: { reaction: '皮疹' },
        notedAt: '2020-05-01',
      })
      .expect(201);
    expect(allergy.body.data).toMatchObject({
      type: 1,
      name: '青霉素',
      detail: { reaction: '皮疹' },
      status: 1,
      notedAt: '2020-05-01',
    });
    expect(allergy.body.data.id).toMatch(/^\d+$/);

    await request(server)
      .post(`/members/${member.id}/health-items`)
      .set(auth(accessToken))
      .send({
        type: 3,
        name: '氨氯地平',
        detail: { dose: '5mg', frequency: '每日一次' },
      })
      .expect(201);

    const list = await request(server)
      .get(`/members/${member.id}/health-items`)
      .set(auth(accessToken))
      .expect(200);
    expect(list.body.data).toHaveLength(2);
    expect(list.body.data.map((i: { type: number }) => i.type)).toEqual([1, 3]);

    const row = await prisma.memberHealthItem.findUnique({
      where: { id: BigInt(allergy.body.data.id) },
    });
    expect(row?.detail).toEqual({ reaction: '皮疹' });

    const itemId = allergy.body.data.id as string;
    const updated = await request(server)
      .put(`/members/${member.id}/health-items/${itemId}`)
      .set(auth(accessToken))
      .send({
        name: '头孢',
        detail: { reaction: '呼吸困难' },
        status: 0,
        notedAt: '2021-06-01',
      })
      .expect(200);
    expect(updated.body.data).toMatchObject({
      name: '头孢',
      detail: { reaction: '呼吸困难' },
      status: 0,
      notedAt: '2021-06-01',
    });

    await request(server)
      .post(`/members/${member.id}/health-items`)
      .set(auth(accessToken))
      .send({ type: 7, name: '非法类型' })
      .expect(400);
    await request(server)
      .post(`/members/${member.id}/health-items`)
      .set(auth(accessToken))
      .send({ type: 5, name: '疫苗', notedAt: '2026-02-30' })
      .expect(400);

    const deleted = await request(server)
      .delete(`/members/${member.id}/health-items/${itemId}`)
      .set(auth(accessToken))
      .expect(200);
    expect(deleted.body.data).toEqual({ deleted: true });

    const afterDelete = await request(server)
      .get(`/members/${member.id}/health-items`)
      .set(auth(accessToken))
      .expect(200);
    expect(afterDelete.body.data).toHaveLength(1);

    const notFound = await request(server)
      .put(`/members/${member.id}/health-items/${itemId}`)
      .set(auth(accessToken))
      .send({ name: '再改' })
      .expect(404);
    expect(notFound.body.code).toBe('HEALTH_ITEM_NOT_FOUND');

    const audit = await prisma.auditLog.findFirst({
      where: {
        userId: BigInt(userId),
        action: 'health_item.delete',
        targetId: BigInt(itemId),
      },
    });
    expect(audit).not.toBeNull();
  });

  it('家庭归属隔离：其他家庭读写返回 403；非所属成员的档案项返回 404', async () => {
    const server = app.getHttpServer();
    const accountA = await login();
    const accountB = await login();
    const memberA1 = await createMember(accountA.accessToken, 'A家奶奶');
    const memberA2 = await createMember(accountA.accessToken, 'A家孩子');

    const created = await request(server)
      .post(`/members/${memberA1.id}/health-items`)
      .set(auth(accountA.accessToken))
      .send({ type: 2, name: '高血压', detail: { note: '10 年' } })
      .expect(201);
    const itemA = created.body.data;

    const memberB = await createMember(accountB.accessToken, 'B家成员');

    const forbiddenList = await request(server)
      .get(`/members/${memberA1.id}/health-items`)
      .set(auth(accountB.accessToken))
      .expect(403);
    expect(forbiddenList.body.code).toBe('FAMILY_FORBIDDEN');

    await request(server)
      .post(`/members/${memberA1.id}/health-items`)
      .set(auth(accountB.accessToken))
      .send({ type: 1, name: '越权新增' })
      .expect(403);

    await request(server)
      .put(`/members/${memberA1.id}/health-items/${itemA.id}`)
      .set(auth(accountB.accessToken))
      .send({ name: '越权修改' })
      .expect(403);

    await request(server)
      .delete(`/members/${memberA1.id}/health-items/${itemA.id}`)
      .set(auth(accountB.accessToken))
      .expect(403);

    // B 用自己的成员 id 操作 A 家庭的档案项 id → 404（不泄露存在性）
    await request(server)
      .put(`/members/${memberB.id}/health-items/${itemA.id}`)
      .set(auth(accountB.accessToken))
      .send({ name: '越权修改' })
      .expect(404);

    // A 家庭内：用另一个成员的路径操作该档案项 → 404
    const wrongMember = await request(server)
      .put(`/members/${memberA2.id}/health-items/${itemA.id}`)
      .set(auth(accountA.accessToken))
      .send({ name: '串成员修改' })
      .expect(404);
    expect(wrongMember.body.code).toBe('HEALTH_ITEM_NOT_FOUND');

    // 原项未被修改
    const list = await request(server)
      .get(`/members/${memberA1.id}/health-items`)
      .set(auth(accountA.accessToken))
      .expect(200);
    expect(list.body.data[0].name).toBe('高血压');
  });
});
