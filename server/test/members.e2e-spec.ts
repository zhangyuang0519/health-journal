import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { PrismaService } from '../src/modules/prisma/prisma.service.js';

function uniquePhone(): string {
  const suffix = `${Date.now()}${Math.floor(Math.random() * 1000)}`.slice(-8);
  return `139${suffix}`;
}

describe('Members (e2e)', () => {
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

  async function login(phone = uniquePhone()) {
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
      refreshToken: verify.body.data.refreshToken as string,
      user: verify.body.data.user as { id: string; currentMemberId: string | null },
    };
  }

  function auth(token: string) {
    return { Authorization: `Bearer ${token}` };
  }

  it('所有成员接口未登录返回 401 AUTH_UNAUTHORIZED', async () => {
    const server = app.getHttpServer();
    const cases: Array<[string, string, Record<string, unknown>?]> = [
      ['get', '/members'],
      ['post', '/members', { name: '测试' }],
      ['get', '/members/1'],
      ['put', '/members/1', { name: '测试' }],
      ['delete', '/members/1'],
      ['put', '/me/current-member', { memberId: '1' }],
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

  it('登录自动建家庭；成员 CRUD、当前成员切换与校验', async () => {
    const { accessToken } = await login();
    const server = app.getHttpServer();

    const empty = await request(server)
      .get('/members')
      .set(auth(accessToken))
      .expect(200);
    expect(empty.body).toEqual({ code: 'OK', data: [] });

    const created = await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: ' 王奶奶 ', relation: ' 奶奶 ' })
      .expect(201);
    const member = created.body.data;
    expect(member).toMatchObject({
      name: '王奶奶',
      relation: '奶奶',
      gender: 0,
      isManaged: false,
    });
    expect(member.id).toMatch(/^\d+$/);

    const second = await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '小明', relation: '', gender: 1, isManaged: true })
      .expect(201);
    expect(second.body.data.relation).toBeNull();

    const list = await request(server)
      .get('/members')
      .set(auth(accessToken))
      .expect(200);
    expect(list.body.data).toHaveLength(2);
    expect(list.body.data.map((m: { name: string }) => m.name)).toEqual([
      '王奶奶',
      '小明',
    ]);

    const detail = await request(server)
      .get(`/members/${member.id}`)
      .set(auth(accessToken))
      .expect(200);
    expect(detail.body.data.name).toBe('王奶奶');

    const updated = await request(server)
      .put(`/members/${member.id}`)
      .set(auth(accessToken))
      .send({ name: '王阿姨', relation: '妈妈' })
      .expect(200);
    expect(updated.body.data).toMatchObject({
      name: '王阿姨',
      relation: '妈妈',
    });

    const switched = await request(server)
      .put('/me/current-member')
      .set(auth(accessToken))
      .send({ memberId: member.id })
      .expect(200);
    expect(switched.body.data).toEqual({ currentMemberId: member.id });

    const me = await request(server)
      .get('/me')
      .set(auth(accessToken))
      .expect(200);
    expect(me.body.data.currentMemberId).toBe(member.id);

    await request(server)
      .put('/me/current-member')
      .set(auth(accessToken))
      .send({ memberId: 'not-a-number' })
      .expect(400);

    await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '' })
      .expect(400);
    await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: 'a'.repeat(33) })
      .expect(400);
    await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '合法', unexpected: true })
      .expect(400);
    await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '合法', gender: 9 })
      .expect(400);
  });

  it('两个账号数据互相隔离：看不到、改不了、删不了、不能设为当前成员', async () => {
    const server = app.getHttpServer();
    const accountA = await login();
    const accountB = await login();

    const createdA = await request(server)
      .post('/members')
      .set(auth(accountA.accessToken))
      .send({ name: 'A家的奶奶', relation: '奶奶' })
      .expect(201);
    const memberA = createdA.body.data;

    const createdB = await request(server)
      .post('/members')
      .set(auth(accountB.accessToken))
      .send({ name: 'B家的孩子', relation: '儿子' })
      .expect(201);
    const memberB = createdB.body.data;

    const listA = await request(server)
      .get('/members')
      .set(auth(accountA.accessToken))
      .expect(200);
    expect(listA.body.data.map((m: { id: string }) => m.id)).toEqual([
      memberA.id,
    ]);

    const listB = await request(server)
      .get('/members')
      .set(auth(accountB.accessToken))
      .expect(200);
    expect(listB.body.data.map((m: { id: string }) => m.id)).toEqual([
      memberB.id,
    ]);

    const forbiddenGet = await request(server)
      .get(`/members/${memberA.id}`)
      .set(auth(accountB.accessToken))
      .expect(403);
    expect(forbiddenGet.body.code).toBe('FAMILY_FORBIDDEN');

    await request(server)
      .put(`/members/${memberA.id}`)
      .set(auth(accountB.accessToken))
      .send({ name: '篡改' })
      .expect(403);

    await request(server)
      .delete(`/members/${memberA.id}`)
      .set(auth(accountB.accessToken))
      .expect(403);

    const forbiddenCurrent = await request(server)
      .put('/me/current-member')
      .set(auth(accountB.accessToken))
      .send({ memberId: memberA.id })
      .expect(403);
    expect(forbiddenCurrent.body.code).toBe('FAMILY_FORBIDDEN');

    const meB = await request(server)
      .get('/me')
      .set(auth(accountB.accessToken))
      .expect(200);
    expect(meB.body.data.currentMemberId).toBeNull();

    // A 的成员未受 B 的越权尝试影响
    const stillA = await request(server)
      .get(`/members/${memberA.id}`)
      .set(auth(accountA.accessToken))
      .expect(200);
    expect(stillA.body.data.name).toBe('A家的奶奶');
  });

  it('删除成员为软删除：列表/详情不可见、清空当前成员并写审计日志', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const created = await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '待删除成员' })
      .expect(201);
    const memberId = created.body.data.id as string;

    await request(server)
      .put('/me/current-member')
      .set(auth(accessToken))
      .send({ memberId })
      .expect(200);

    const deleted = await request(server)
      .delete(`/members/${memberId}`)
      .set(auth(accessToken))
      .expect(200);
    expect(deleted.body.data).toEqual({ deleted: true });

    const list = await request(server)
      .get('/members')
      .set(auth(accessToken))
      .expect(200);
    expect(list.body.data).toEqual([]);

    const notFound = await request(server)
      .get(`/members/${memberId}`)
      .set(auth(accessToken))
      .expect(404);
    expect(notFound.body.code).toBe('MEMBER_NOT_FOUND');

    const me = await request(server)
      .get('/me')
      .set(auth(accessToken))
      .expect(200);
    expect(me.body.data.currentMemberId).toBeNull();

    const audit = await prisma.auditLog.findFirst({
      where: { action: 'member.delete', targetId: BigInt(memberId) },
    });
    expect(audit).not.toBeNull();
    expect(audit?.targetType).toBe('member');
  });

  it('每个家庭最多 8 位健康成员，第 9 位返回 409 MEMBER_LIMIT_EXCEEDED', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    for (let i = 1; i <= 8; i += 1) {
      await request(server)
        .post('/members')
        .set(auth(accessToken))
        .send({ name: `成员${i}` })
        .expect(201);
    }

    const ninth = await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '成员9' })
      .expect(409);
    expect(ninth.body.code).toBe('MEMBER_LIMIT_EXCEEDED');

    const list = await request(server)
      .get('/members')
      .set(auth(accessToken))
      .expect(200);
    expect(list.body.data).toHaveLength(8);
  });

  it('完整档案字段：紧急联系人密文入库、可清空；儿童档案需监护人确认', async () => {
    const server = app.getHttpServer();
    const { accessToken, user } = await login();

    const created = await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({
        name: '王奶奶',
        relation: '奶奶',
        gender: 2,
        birthDate: '1955-03-08',
        heightCm: 160.5,
        weightKg: 55.5,
        bloodType: 1,
        isManaged: true,
        emergencyContact: { name: '张三', phone: '13800138000' },
      })
      .expect(201);
    const member = created.body.data;
    expect(member).toMatchObject({
      name: '王奶奶',
      gender: 2,
      birthDate: '1955-03-08',
      heightCm: 160.5,
      weightKg: 55.5,
      bloodType: 1,
      isManaged: true,
      isChild: false,
      emergencyContact: { name: '张三', phone: '13800138000' },
    });

    const row = await prisma.member.findUnique({
      where: { id: BigInt(member.id) },
    });
    expect(row?.emergencyContactEnc).toBeTruthy();
    expect(row?.emergencyContactEnc).not.toContain('13800138000');
    expect(row?.emergencyContactEnc).not.toContain('张三');

    // 局部更新 + 清空紧急联系人
    const updated = await request(server)
      .put(`/members/${member.id}`)
      .set(auth(accessToken))
      .send({ heightCm: 161.2, emergencyContact: null })
      .expect(200);
    expect(updated.body.data.heightCm).toBe(161.2);
    expect(updated.body.data.emergencyContact).toBeNull();
    expect(updated.body.data.birthDate).toBe('1955-03-08');

    // 非法出生日期（不存在的日期）返回 400
    const invalidDate = await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '错日期', birthDate: '2026-02-30' })
      .expect(400);
    expect(invalidDate.body.code).toBe('MEMBER_INVALID_BIRTH_DATE');

    const childBirth = `${new Date().getFullYear() - 5}-01-01`;

    // 儿童档案未勾选监护人确认 → 400 GUARDIAN_CONFIRM_REQUIRED
    const noGuardian = await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '小宝', birthDate: childBirth })
      .expect(400);
    expect(noGuardian.body.code).toBe('GUARDIAN_CONFIRM_REQUIRED');

    // 勾选后创建成功，返回 isChild=true 并写入 user_consents(type=3)
    const child = await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '小宝', birthDate: childBirth, guardianConfirmed: true })
      .expect(201);
    expect(child.body.data.isChild).toBe(true);
    expect(child.body.data.birthDate).toBe(childBirth);

    const consent = await prisma.userConsent.findFirst({
      where: { userId: BigInt(user.id), consentType: 3 },
    });
    expect(consent).not.toBeNull();
    expect(consent?.version).toBe('1.0');

    // 成人改为儿童：不确认 400，确认后可更新
    const adultToChild = await request(server)
      .put(`/members/${member.id}`)
      .set(auth(accessToken))
      .send({ birthDate: childBirth })
      .expect(400);
    expect(adultToChild.body.code).toBe('GUARDIAN_CONFIRM_REQUIRED');

    const updatedToChild = await request(server)
      .put(`/members/${member.id}`)
      .set(auth(accessToken))
      .send({ birthDate: childBirth, guardianConfirmed: true })
      .expect(200);
    expect(updatedToChild.body.data.isChild).toBe(true);
  });

  it('出生日期缺失时不触发儿童确认；档案字段类型校验', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();

    const noBirth = await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '未填生日' })
      .expect(201);
    expect(noBirth.body.data.birthDate).toBeNull();
    expect(noBirth.body.data.isChild).toBe(false);
    expect(noBirth.body.data.emergencyContact).toBeNull();

    await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '超范围身高', heightCm: 500 })
      .expect(400);
    await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({
        name: '坏联系人',
        emergencyContact: { name: '张三', phone: '12345' },
      })
      .expect(400);
    await request(server)
      .post('/members')
      .set(auth(accessToken))
      .send({ name: '坏血型', bloodType: 9 })
      .expect(400);
  });
});
