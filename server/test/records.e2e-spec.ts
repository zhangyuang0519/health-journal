import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { PrismaService } from '../src/modules/prisma/prisma.service.js';

function uniquePhone(): string {
  const suffix = `${Date.now()}${Math.floor(Math.random() * 1000)}`.slice(-8);
  return `137${suffix}`;
}

function uniqueSuffix(): string {
  return `${Date.now()}${Math.floor(Math.random() * 1000)}`.slice(-9);
}

describe('Records & metrics (e2e)', () => {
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

  async function createMember(
    token: string,
    body: Record<string, unknown>,
  ) {
    const res = await request(app.getHttpServer())
      .post('/members')
      .set(auth(token))
      .send(body)
      .expect(201);
    return res.body.data as { id: string; name: string };
  }

  async function createTestMetric(
    suffix: string,
    overrides: Record<string, unknown> = {},
  ) {
    const code = `E2E-HGB-${suffix}`;
    const metric = await prisma.metric.upsert({
      where: { code },
      update: {},
      create: {
        code,
        name: `测试血红蛋白${suffix}`,
        aliases: [`测试血红${suffix}`, `HGB-T-${suffix}`],
        category: '血常规',
        defaultUnit: 'g/L',
        conversions: { 'g/L': 1, 'g/dL': 10 },
        isTrendable: true,
        refRules: [
          {
            sex: 'female',
            ageMin: 18,
            ageMax: 150,
            min: 115,
            max: 150,
            text: '115–150',
          },
        ],
      },
      ...overrides,
    });
    return metric;
  }

  it('所有记录与指标接口未登录返回 401 AUTH_UNAUTHORIZED', async () => {
    const server = app.getHttpServer();
    const cases: Array<[string, string, Record<string, unknown>?]> = [
      ['get', '/records?member_id=1'],
      [
        'post',
        '/records',
        { member_id: '1', type: 1, occurredAt: '2026-06-01', items: [] },
      ],
      ['get', '/records/1'],
      ['put', '/records/1', { notes: 'x' }],
      ['delete', '/records/1'],
      ['post', '/records/1/items', { name: 'X', valueNum: 1 }],
      ['post', '/records/1/confirm'],
      ['get', '/metrics?q=血糖'],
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

  it('指标词典搜索：按名称/别名/编码匹配并支持 limit 校验', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const suffix = uniqueSuffix();
    await createTestMetric(suffix);

    const byAlias = await request(server)
      .get(`/metrics?q=${encodeURIComponent(`测试血红${suffix}`)}`)
      .set(auth(accessToken))
      .expect(200);
    expect(byAlias.body.data).toHaveLength(1);
    expect(byAlias.body.data[0]).toMatchObject({
      code: `E2E-HGB-${suffix}`,
      defaultUnit: 'g/L',
      conversions: { 'g/L': 1, 'g/dL': 10 },
    });
    expect(byAlias.body.data[0].refRules[0]).toMatchObject({
      sex: 'female',
      min: 115,
      max: 150,
    });

    const byCode = await request(server)
      .get(`/metrics?q=HGB-T-${suffix}&limit=5`)
      .set(auth(accessToken))
      .expect(200);
    expect(byCode.body.data.map((m: { code: string }) => m.code)).toContain(
      `E2E-HGB-${suffix}`,
    );

    await request(server)
      .get('/metrics?limit=0')
      .set(auth(accessToken))
      .expect(400);
  });

  it('记录全流程：体检报告指标标准化/自动标记、列表过滤、编辑替换、追加、确认、删除、审计', async () => {
    const server = app.getHttpServer();
    const { accessToken, userId } = await login();
    const suffix = uniqueSuffix();
    const metric = await createTestMetric(suffix);
    const member = await createMember(accessToken, {
      name: `测试妈妈${suffix}`,
      gender: 2,
      birthDate: '1985-01-01',
    });

    const created = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 1,
        title: '2026 年体检',
        occurredAt: '2026-06-01',
        facility: '市第一人民医院',
        items: [
          { metricId: metric.id.toString(), valueNum: 10, unit: 'g/dL' },
          { name: '自定义项', valueText: '阴性' },
          {
            name: '印刷范围项',
            valueNum: 100,
            unit: 'g/L',
            refMin: 90,
            refMax: 110,
            refText: '90-110',
          },
        ],
      })
      .expect(201);

    const record = created.body.data as {
      id: string;
      type: number;
      source: number;
      status: number;
      items: Array<Record<string, unknown>>;
    };
    expect(record).toMatchObject({
      type: 1,
      title: '2026 年体检',
      facility: '市第一人民医院',
      source: 2,
      status: 2,
      occurredAt: '2026-06-01T00:00:00.000Z',
    });
    expect(record.items).toHaveLength(3);
    expect(record.items[0]).toMatchObject({
      metricId: metric.id.toString(),
      name: `测试血红蛋白${suffix}`,
      category: '血常规',
      valueNum: 100,
      unit: 'g/L',
      refMin: 115,
      refMax: 150,
      refText: '115–150',
      flag: 2,
    });
    expect(record.items[1]).toMatchObject({
      metricId: null,
      name: '自定义项',
      valueNum: null,
      valueText: '阴性',
      flag: null,
    });
    expect(record.items[2]).toMatchObject({
      name: '印刷范围项',
      refMin: 90,
      refMax: 110,
      refText: '90-110',
      flag: 0,
    });

    // 列表与过滤
    const list = await request(server)
      .get(`/records?member_id=${member.id}&type=1`)
      .set(auth(accessToken))
      .expect(200);
    expect(list.body.data).toHaveLength(1);
    expect(list.body.data[0].id).toBe(record.id);

    const inRange = await request(server)
      .get(`/records?member_id=${member.id}&from=2026-06-01&to=2026-06-01`)
      .set(auth(accessToken))
      .expect(200);
    expect(inRange.body.data).toHaveLength(1);
    const outRange = await request(server)
      .get(`/records?member_id=${member.id}&from=2026-06-02`)
      .set(auth(accessToken))
      .expect(200);
    expect(outRange.body.data).toHaveLength(0);

    // 详情
    const detail = await request(server)
      .get(`/records/${record.id}`)
      .set(auth(accessToken))
      .expect(200);
    expect(detail.body.data.items).toHaveLength(3);

    // 编辑：字段更新 + items 整体替换
    const updated = await request(server)
      .put(`/records/${record.id}`)
      .set(auth(accessToken))
      .send({
        notes: '复查',
        items: [
          { metricId: metric.id.toString(), valueNum: 160, unit: 'g/L' },
        ],
      })
      .expect(200);
    expect(updated.body.data.notes).toBe('复查');
    expect(updated.body.data.items).toHaveLength(1);
    expect(updated.body.data.items[0]).toMatchObject({
      valueNum: 160,
      flag: 1,
    });

    // 追加指标项
    const added = await request(server)
      .post(`/records/${record.id}/items`)
      .set(auth(accessToken))
      .send({ name: '追加项', valueNum: 1 })
      .expect(201);
    expect(added.body.data).toMatchObject({ name: '追加项', valueNum: 1 });

    const afterAdd = await request(server)
      .get(`/records/${record.id}`)
      .set(auth(accessToken))
      .expect(200);
    expect(afterAdd.body.data.items).toHaveLength(2);

    // 确认
    const confirmed = await request(server)
      .post(`/records/${record.id}/confirm`)
      .set(auth(accessToken))
      .expect(200);
    expect(confirmed.body.data.status).toBe(2);

    // 删除
    const deleted = await request(server)
      .delete(`/records/${record.id}`)
      .set(auth(accessToken))
      .expect(200);
    expect(deleted.body.data).toEqual({ deleted: true });

    const afterDelete = await request(server)
      .get(`/records/${record.id}`)
      .set(auth(accessToken))
      .expect(404);
    expect(afterDelete.body.code).toBe('RECORD_NOT_FOUND');

    const listAfterDelete = await request(server)
      .get(`/records?member_id=${member.id}`)
      .set(auth(accessToken))
      .expect(200);
    expect(listAfterDelete.body.data).toHaveLength(0);

    const audit = await prisma.auditLog.findFirst({
      where: {
        userId: BigInt(userId),
        action: 'record.delete',
        targetId: BigInt(record.id),
      },
    });
    expect(audit).not.toBeNull();
  });

  it('五种记录类型：就诊 / 复诊提醒 / 日常测量 / 用药可写入并保留 extra', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const member = await createMember(accessToken, { name: '测试爸爸' });

    const visit = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 2,
        occurredAt: '2026-06-01T09:30:00+08:00',
        facility: '市第一人民医院',
        department: '心内科',
        doctor: '李医生',
        diagnosis: '原发性高血压',
        notes: '遵医嘱服药',
        extra: { prescription: '氨氯地平', fee: '120' },
      })
      .expect(201);
    expect(visit.body.data).toMatchObject({
      type: 2,
      facility: '市第一人民医院',
      department: '心内科',
      doctor: '李医生',
      diagnosis: '原发性高血压',
      extra: { prescription: '氨氯地平', fee: '120' },
      items: [],
      occurredAt: '2026-06-01T01:30:00.000Z',
    });

    const reminder = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 3,
        title: '心内科复查',
        occurredAt: '2026-07-15',
        extra: { remindAt: '2026-07-14' },
      })
      .expect(201);
    expect(reminder.body.data).toMatchObject({
      type: 3,
      extra: { remindAt: '2026-07-14' },
    });

    const measure = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 4,
        occurredAt: '2026-06-02T08:00:00+08:00',
        items: [
          { name: '收缩压', valueNum: 135, unit: 'mmHg' },
          { name: '舒张压', valueNum: 85, unit: 'mmHg' },
        ],
      })
      .expect(201);
    expect(measure.body.data.items).toHaveLength(2);

    const medication = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 5,
        title: '氨氯地平',
        occurredAt: '2026-06-01',
        extra: {
          drugName: '氨氯地平',
          dose: '5mg',
          frequency: '每日一次',
          startAt: '2026-06-01',
          endAt: null,
        },
      })
      .expect(201);
    expect(medication.body.data.extra).toMatchObject({
      drugName: '氨氯地平',
      frequency: '每日一次',
    });
  });

  it('输入校验：指标项规则、时间、extra、metricId', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const member = await createMember(accessToken, { name: '校验成员' });

    const notAllowed = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 2,
        occurredAt: '2026-06-01',
        items: [{ name: 'X', valueNum: 1 }],
      })
      .expect(400);
    expect(notAllowed.body.code).toBe('RECORD_ITEMS_NOT_ALLOWED');

    const required = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({ member_id: member.id, type: 1, occurredAt: '2026-06-01' })
      .expect(400);
    expect(required.body.code).toBe('RECORD_ITEMS_REQUIRED');

    const badTime = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({ member_id: member.id, type: 2, occurredAt: '2026-02-30' })
      .expect(400);
    expect(badTime.body.code).toBe('RECORD_INVALID_TIME');

    const badExtra = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 2,
        occurredAt: '2026-06-01',
        extra: { note: 'x'.repeat(4100) },
      })
      .expect(400);
    expect(badExtra.body.code).toBe('RECORD_EXTRA_TOO_LARGE');

    const badMetric = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 4,
        occurredAt: '2026-06-01',
        items: [{ metricId: '999999999', valueNum: 1 }],
      })
      .expect(400);
    expect(badMetric.body.code).toBe('RECORD_METRIC_NOT_FOUND');

    const missingValue = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 4,
        occurredAt: '2026-06-01',
        items: [{ name: '空值项' }],
      })
      .expect(400);
    expect(missingValue.body.code).toBe('RECORD_ITEM_VALUE_REQUIRED');

    // 更新接口不允许修改 member_id / type（forbidNonWhitelisted）
    const created = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 2,
        occurredAt: '2026-06-01',
        notes: '原备注',
      })
      .expect(201);
    await request(server)
      .put(`/records/${created.body.data.id}`)
      .set(auth(accessToken))
      .send({ type: 3 })
      .expect(400);
  });

  it('家庭归属隔离：其他家庭读写记录返回 403；记录不存在 404', async () => {
    const server = app.getHttpServer();
    const accountA = await login();
    const accountB = await login();
    const memberA = await createMember(accountA.accessToken, {
      name: 'A家成员',
    });
    const memberB = await createMember(accountB.accessToken, {
      name: 'B家成员',
    });

    const created = await request(server)
      .post('/records')
      .set(auth(accountA.accessToken))
      .send({
        member_id: memberA.id,
        type: 2,
        occurredAt: '2026-06-01',
        facility: 'A 的医院',
      })
      .expect(201);
    const recordId = created.body.data.id as string;

    const forbiddenList = await request(server)
      .get(`/records?member_id=${memberA.id}`)
      .set(auth(accountB.accessToken))
      .expect(403);
    expect(forbiddenList.body.code).toBe('FAMILY_FORBIDDEN');

    await request(server)
      .post('/records')
      .set(auth(accountB.accessToken))
      .send({
        member_id: memberA.id,
        type: 2,
        occurredAt: '2026-06-01',
      })
      .expect(403);

    await request(server)
      .get(`/records/${recordId}`)
      .set(auth(accountB.accessToken))
      .expect(403);
    await request(server)
      .put(`/records/${recordId}`)
      .set(auth(accountB.accessToken))
      .send({ notes: '越权修改' })
      .expect(403);
    await request(server)
      .delete(`/records/${recordId}`)
      .set(auth(accountB.accessToken))
      .expect(403);
    await request(server)
      .post(`/records/${recordId}/items`)
      .set(auth(accountB.accessToken))
      .send({ name: '越权追加', valueNum: 1 })
      .expect(403);
    await request(server)
      .post(`/records/${recordId}/confirm`)
      .set(auth(accountB.accessToken))
      .expect(403);

    // B 自己的成员 id 查询自己的记录正常
    const own = await request(server)
      .get(`/records?member_id=${memberB.id}`)
      .set(auth(accountB.accessToken))
      .expect(200);
    expect(own.body.data).toEqual([]);

    // 指标词典是全局数据：任意登录账号可查
    await request(server)
      .get('/metrics?q=HGB')
      .set(auth(accountB.accessToken))
      .expect(200);

    // 不存在的记录 / 非法 id
    await request(server)
      .get('/records/999999999999')
      .set(auth(accountA.accessToken))
      .expect(404);
    await request(server)
      .get('/records/abc')
      .set(auth(accountA.accessToken))
      .expect(404);
  });
});
