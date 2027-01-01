import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { PrismaService } from '../src/modules/prisma/prisma.service.js';

function uniquePhone(): string {
  const suffix = `${Date.now()}${Math.floor(Math.random() * 1000)}`.slice(-8);
  return `136${suffix}`;
}

function uniqueSuffix(): string {
  return `${Date.now()}${Math.floor(Math.random() * 1000)}`.slice(-9);
}

describe('Trend series (e2e)', () => {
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

  async function createMember(token: string, body: Record<string, unknown>) {
    const res = await request(app.getHttpServer())
      .post('/members')
      .set(auth(token))
      .send(body)
      .expect(201);
    return res.body.data as { id: string; name: string };
  }

  async function createTrendMetric(suffix: string) {
    return prisma.metric.upsert({
      where: { code: `E2E-TRD-${suffix}` },
      update: {},
      create: {
        code: `E2E-TRD-${suffix}`,
        name: `测试趋势指标${suffix}`,
        aliases: [`趋势指标${suffix}`],
        category: '血常规',
        defaultUnit: 'g/L',
        conversions: { 'g/L': 1, 'g/dL': 10 },
        isTrendable: true,
        refRules: [
          {
            sex: 'all',
            ageMin: 0,
            ageMax: 150,
            min: 115,
            max: 150,
            text: '115–150',
          },
        ],
      },
    });
  }

  it('趋势接口未登录返回 401 AUTH_UNAUTHORIZED', async () => {
    const server = app.getHttpServer();
    const cases: Array<[string, string]> = [
      ['get', '/members/1/metrics/trends'],
      ['get', '/members/1/metrics/GLU/series'],
    ];
    for (const [method, path] of cases) {
      const req = (
        request(server) as unknown as {
          [key: string]: (url: string) => request.Test;
        }
      )[method](path);
      const res = await req.expect(401);
      expect(res.body.code).toBe('AUTH_UNAUTHORIZED');
    }
  });

  it('时间序列：按时间升序、单位换算、印刷参考范围优先并提供指标列表', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const suffix = uniqueSuffix();
    const metric = await createTrendMetric(suffix);
    const member = await createMember(accessToken, {
      name: `趋势成员${suffix}`,
      gender: 1,
      birthDate: '1990-01-01',
    });

    // 第一条：g/dL 录入，按词典换算到 g/L（×10），并使用词典默认范围
    await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 1,
        occurredAt: '2026-05-01',
        items: [
          {
            metricId: metric.id.toString(),
            valueNum: 10,
            unit: 'g/dL',
            refMin: 11.5,
            refMax: 15,
            refText: '11.5-15 g/dL',
          },
          { name: '自定义项', valueNum: 3 },
        ],
      })
      .expect(201);

    // 第二条：印刷参考范围 110-140
    await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 1,
        occurredAt: '2026-06-01',
        items: [
          {
            metricId: metric.id.toString(),
            valueNum: 120,
            unit: 'g/L',
            refMin: 110,
            refMax: 140,
            refText: '110-140',
          },
        ],
      })
      .expect(201);

    // 第三条：日常测量，最新印刷参考范围 110-140
    await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 4,
        occurredAt: '2026-07-01T08:30:00+08:00',
        items: [
          {
            metricId: metric.id.toString(),
            valueNum: 125,
            unit: 'g/L',
            refMin: 110,
            refMax: 140,
            refText: '110-140',
          },
        ],
      })
      .expect(201);

    const list = await request(server)
      .get(`/members/${member.id}/metrics/trends`)
      .set(auth(accessToken))
      .expect(200);
    expect(list.body.data).toHaveLength(1);
    expect(list.body.data[0]).toMatchObject({
      code: metric.code,
      name: metric.name,
      unit: 'g/L',
      pointCount: 3,
      latestValue: 125,
      latestFlag: 0,
    });
    expect(list.body.data[0].latestAt).toContain('2026-07-01');

    const series = await request(server)
      .get(`/members/${member.id}/metrics/${metric.code}/series`)
      .set(auth(accessToken))
      .expect(200);
    const data = series.body.data as {
      metric: { code: string; name: string };
      unit: string;
      skippedPoints: number;
      points: Array<Record<string, unknown>>;
      reference: Record<string, unknown>;
    };
    expect(data.metric).toMatchObject({
      code: metric.code,
      name: metric.name,
      category: '血常规',
      defaultUnit: 'g/L',
      isTrendable: true,
    });
    expect(data.unit).toBe('g/L');
    expect(data.skippedPoints).toBe(0);
    expect(data.points).toHaveLength(3);
    expect(data.points[0]).toMatchObject({
      occurredAt: '2026-05-01T00:00:00.000Z',
      valueNum: 100,
      unit: 'g/L',
      sourceUnit: 'g/dL',
      converted: true,
      refMin: 115,
      refMax: 150,
      flag: 2,
    });
    expect(data.points[1]).toMatchObject({
      occurredAt: '2026-06-01T00:00:00.000Z',
      valueNum: 120,
      unit: 'g/L',
      sourceUnit: 'g/L',
      converted: false,
      refMin: 110,
      refMax: 140,
      refText: '110-140',
      flag: 0,
    });
    expect(data.points[2]).toMatchObject({
      recordType: 4,
      valueNum: 125,
      refMin: 110,
      refMax: 140,
    });
    // 参考区间带取最近一条带印刷范围的点
    expect(data.reference).toEqual({
      min: 110,
      max: 140,
      text: '110-140',
      source: 'record',
    });

    // 未知指标 404；不支持趋势的指标 400
    const missing = await request(server)
      .get(`/members/${member.id}/metrics/NOPE-${suffix}/series`)
      .set(auth(accessToken))
      .expect(404);
    expect(missing.body.code).toBe('METRIC_NOT_FOUND');

    const nonTrendable = await prisma.metric.upsert({
      where: { code: `E2E-NT-${suffix}` },
      update: {},
      create: {
        code: `E2E-NT-${suffix}`,
        name: `测试不可画趋势${suffix}`,
        aliases: [],
        category: '尿常规',
        defaultUnit: null,
        conversions: {},
        isTrendable: false,
        refRules: [],
      },
    });
    const notTrendable = await request(server)
      .get(`/members/${member.id}/metrics/${nonTrendable.code}/series`)
      .set(auth(accessToken))
      .expect(400);
    expect(notTrendable.body.code).toBe('METRIC_NOT_TRENDABLE');
  });

  it('越权：访问其他家庭的成员趋势返回 403，成员不存在返回 404', async () => {
    const server = app.getHttpServer();
    const userA = await login();
    const userB = await login();
    const memberA = await createMember(userA.accessToken, {
      name: '家庭A成员',
      gender: 2,
    });

    await request(server)
      .get(`/members/${memberA.id}/metrics/trends`)
      .set(auth(userB.accessToken))
      .expect(403);
    await request(server)
      .get(`/members/${memberA.id}/metrics/GLU/series`)
      .set(auth(userB.accessToken))
      .expect(403);
    await request(server)
      .get('/members/99999999/metrics/trends')
      .set(auth(userB.accessToken))
      .expect(404);
  });
});
