import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { PrismaService } from '../src/modules/prisma/prisma.service.js';
import { RedisService } from '../src/modules/redis/redis.service.js';

function uniquePhone(prefix = '137'): string {
  const suffix = `${Date.now()}${Math.floor(Math.random() * 1000)}`.slice(-8);
  return `${prefix}${suffix}`;
}

describe('Family space (e2e)', () => {
  let app: INestApplication;
  let prisma: PrismaService;
  let redis: RedisService;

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
    redis = app.get(RedisService);
    const keys = await redis.client.keys('family:join:*');
    if (keys.length > 0) await redis.client.del(...keys);
  });

  afterAll(async () => {
    const keys = await redis.client.keys('family:join:*');
    if (keys.length > 0) await redis.client.del(...keys);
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
      phone,
    };
  }

  function auth(token: string) {
    return { Authorization: `Bearer ${token}` };
  }

  async function createMember(
    token: string,
    body: Record<string, unknown>,
  ): Promise<{ id: string; name: string }> {
    const res = await request(app.getHttpServer())
      .post('/members')
      .set(auth(token))
      .send(body)
      .expect(201);
    return res.body.data;
  }

  async function generateInviteCode(token: string): Promise<string> {
    const res = await request(app.getHttpServer())
      .post('/families/current/invite-code')
      .set(auth(token))
      .expect(200);
    expect(res.body.data.inviteCode).toMatch(/^\d{6}$/);
    return res.body.data.inviteCode as string;
  }

  async function createRecord(
    token: string,
    memberId: string,
  ): Promise<{ id: string }> {
    const res = await request(app.getHttpServer())
      .post('/records')
      .set(auth(token))
      .send({
        member_id: memberId,
        type: 4,
        occurredAt: '2027-01-01T09:00:00+08:00',
        items: [
          { name: '空腹血糖', valueNum: 6.1, unit: 'mmol/L' },
        ],
      })
      .expect(201);
    return res.body.data;
  }

  it('所有家庭管理接口未登录返回 401 AUTH_UNAUTHORIZED', async () => {
    const server = app.getHttpServer();
    const cases: Array<[string, string, Record<string, unknown>?]> = [
      ['get', '/families/current'],
      ['post', '/families/current/invite-code'],
      ['get', '/families/current/users'],
      ['post', '/families/join', { inviteCode: '123456' }],
      ['delete', '/families/current/users/1'],
      ['post', '/families/current/transfer', { userId: '1' }],
      ['post', '/families/current/dissolve'],
      ['post', '/families/current/dissolve/cancel'],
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

  it('邀请码生成/重置、凭码加入、成员列表一致；移除后立即失去旧家庭全部数据访问权(403)', async () => {
    const server = app.getHttpServer();
    const accountA = await login();
    const accountB = await login();
    const member = await createMember(accountA.accessToken, {
      name: '王奶奶',
      birthDate: '1950-01-01',
    });
    const record = await createRecord(accountA.accessToken, member.id);
    const healthItem = await request(server)
      .post(`/members/${member.id}/health-items`)
      .set(auth(accountA.accessToken))
      .send({ type: 1, name: '青霉素', detail: { reaction: '皮疹' } })
      .expect(201);
    const conversation = await request(server)
      .post('/conversations')
      .set(auth(accountA.accessToken))
      .send({ member_id: member.id })
      .expect(201);
    const ocrTask = await prisma.ocrTask.create({
      data: { memberId: BigInt(member.id), fileIds: ['1'], status: 0 },
    });

    const familyA = await request(server)
      .get('/families/current')
      .set(auth(accountA.accessToken))
      .expect(200);
    expect(familyA.body.data).toMatchObject({
      myRole: 1,
      userCount: 1,
      memberCount: 1,
      inviteCode: null,
      dissolveRequestedAt: null,
    });
    const familyId = familyA.body.data.id as string;

    const code1 = await generateInviteCode(accountA.accessToken);
    const listed = await request(server)
      .get('/families/current')
      .set(auth(accountA.accessToken))
      .expect(200);
    expect(listed.body.data.inviteCode).toBe(code1);
    expect(listed.body.data.inviteCodeExpiresAt).not.toBeNull();

    // 重置后旧码失效（极小概率撞码时再生成一次）
    let code2 = await generateInviteCode(accountA.accessToken);
    for (let i = 0; i < 3 && code2 === code1; i += 1) {
      code2 = await generateInviteCode(accountA.accessToken);
    }
    expect(code2).not.toBe(code1);
    const oldCode = await request(server)
      .post('/families/join')
      .set(auth(accountB.accessToken))
      .send({ inviteCode: code1 })
      .expect(400);
    expect(oldCode.body.code).toBe('FAMILY_INVITE_INVALID');

    // B 凭新码加入：角色管理者，能看到与 A 一致的成员列表
    const joined = await request(server)
      .post('/families/join')
      .set(auth(accountB.accessToken))
      .send({ inviteCode: code2 })
      .expect(200);
    expect(joined.body.data).toMatchObject({
      id: familyId,
      myRole: 2,
      userCount: 2,
      memberCount: 1,
    });

    const membersA = await request(server)
      .get('/members')
      .set(auth(accountA.accessToken))
      .expect(200);
    const membersB = await request(server)
      .get('/members')
      .set(auth(accountB.accessToken))
      .expect(200);
    expect(membersB.body.data.map((m: { id: string }) => m.id)).toEqual(
      membersA.body.data.map((m: { id: string }) => m.id),
    );

    const users = await request(server)
      .get('/families/current/users')
      .set(auth(accountB.accessToken))
      .expect(200);
    expect(users.body.data).toHaveLength(2);
    expect(users.body.data[0]).toMatchObject({
      userId: accountA.userId,
      role: 1,
      isSelf: false,
    });
    expect(users.body.data[0].phoneMasked).toMatch(/^1\d{2}\*{4}\d{4}$/);
    expect(users.body.data[1]).toMatchObject({
      userId: accountB.userId,
      role: 2,
      isSelf: true,
    });

    // 管理者可邀请；但移除/转让/解散仅所有者
    await generateInviteCode(accountB.accessToken);
    const removeByManager = await request(server)
      .delete(`/families/current/users/${accountA.userId}`)
      .set(auth(accountB.accessToken))
      .expect(403);
    expect(removeByManager.body.code).toBe('FAMILY_OWNER_REQUIRED');
    await request(server)
      .post('/families/current/transfer')
      .set(auth(accountB.accessToken))
      .send({ userId: accountA.userId })
      .expect(403);
    await request(server)
      .post('/families/current/dissolve')
      .set(auth(accountB.accessToken))
      .expect(403);
    await request(server)
      .post('/families/current/dissolve/cancel')
      .set(auth(accountB.accessToken))
      .expect(403);

    // B 被移除前可访问
    await request(server)
      .get(`/members/${member.id}`)
      .set(auth(accountB.accessToken))
      .expect(200);

    const removed = await request(server)
      .delete(`/families/current/users/${accountB.userId}`)
      .set(auth(accountA.accessToken))
      .expect(200);
    expect(removed.body.data).toEqual({ removed: true });

    // 移除后立即 403：成员 / 健康档案项 / 记录 / 趋势 / 会话 / 文件 / OCR / 当前成员
    const forbiddenCases: Array<
      [string, string, Record<string, unknown>?]
    > = [
      ['get', `/members/${member.id}`],
      ['put', `/members/${member.id}`, { name: '改名' }],
      ['delete', `/members/${member.id}`],
      ['get', `/members/${member.id}/health-items`],
      [
        'post',
        `/members/${member.id}/health-items`,
        { type: 1, name: '花生' },
      ],
      [
        'put',
        `/members/${member.id}/health-items/${healthItem.body.data.id as string}`,
        { type: 1, name: '青霉素2' },
      ],
      [
        'delete',
        `/members/${member.id}/health-items/${healthItem.body.data.id as string}`,
      ],
      ['get', `/records?member_id=${member.id}`],
      [
        'post',
        '/records',
        {
          member_id: member.id,
          type: 4,
          occurredAt: '2027-01-01T09:00:00+08:00',
          items: [{ name: '空腹血糖', valueNum: 6.1, unit: 'mmol/L' }],
        },
      ],
      ['get', `/records/${record.id}`],
      ['put', `/records/${record.id}`, { title: '改名' }],
      ['delete', `/records/${record.id}`],
      [
        'post',
        `/records/${record.id}/items`,
        { name: '空腹血糖', valueNum: 5.5, unit: 'mmol/L' },
      ],
      ['post', `/records/${record.id}/confirm`],
      ['get', `/members/${member.id}/metrics/trends`],
      ['get', `/members/${member.id}/metrics/GLU/series`],
      ['get', `/conversations?member_id=${member.id}`],
      ['post', '/conversations', { member_id: member.id }],
      [
        'get',
        `/conversations/${conversation.body.data.id as string}/messages`,
      ],
      [
        'post',
        `/conversations/${conversation.body.data.id as string}/messages`,
        { content: '越权提问' },
      ],
      [
        'delete',
        `/conversations/${conversation.body.data.id as string}`,
      ],
      [
        'post',
        '/files/upload-ticket',
        { member_id: member.id, file_name: 'report.pdf' },
      ],
      [
        'post',
        '/files/complete',
        {
          member_id: member.id,
          oss_key: 'uploads/1/1/00000000-0000-0000-0000-000000000000.pdf',
        },
      ],
      ['get', `/ocr/tasks/${ocrTask.id.toString()}`],
      ['put', '/me/current-member', { memberId: member.id }],
    ];
    for (const [method, path, body] of forbiddenCases) {
      const req = (
        request(server) as unknown as {
          [key: string]: (url: string) => request.Test;
        }
      )[method](path).set(auth(accountB.accessToken));
      const res = await (body ? req.send(body) : req);
      if (res.status !== 403) {
        throw new Error(
          `${method.toUpperCase()} ${path} 期望 403，实际 ${res.status}: ${JSON.stringify(res.body)}`,
        );
      }
    }

    // B 已被移出：回到自动新建的个人家庭，成员列表为空
    const bMembers = await request(server)
      .get('/members')
      .set(auth(accountB.accessToken))
      .expect(200);
    expect(bMembers.body.data).toEqual([]);
    const bFamily = await request(server)
      .get('/families/current')
      .set(auth(accountB.accessToken))
      .expect(200);
    expect(bFamily.body.data.id).not.toBe(familyId);
    expect(bFamily.body.data).toMatchObject({
      myRole: 1,
      userCount: 1,
      memberCount: 0,
    });

    // 所有者不能被移除；未知账号 404
    const removeOwner = await request(server)
      .delete(`/families/current/users/${accountA.userId}`)
      .set(auth(accountA.accessToken))
      .expect(400);
    expect(removeOwner.body.code).toBe('FAMILY_CANNOT_REMOVE_OWNER');
    const removeMissing = await request(server)
      .delete('/families/current/users/999999999999')
      .set(auth(accountA.accessToken))
      .expect(404);
    expect(removeMissing.body.code).toBe('FAMILY_USER_NOT_FOUND');

    // 审计日志
    const actions = [
      'family.invite_code_generate',
      'family.join',
      'family.remove_user',
    ];
    for (const action of actions) {
      const log = await prisma.auditLog.findFirst({ where: { action } });
      expect(log).not.toBeNull();
    }
  });

  it('转让所有者：角色交换、原所有者失去管理权限、新所有者可移除原所有者', async () => {
    const server = app.getHttpServer();
    const accountA = await login();
    const accountB = await login();
    const member = await createMember(accountA.accessToken, { name: '王爷爷' });
    const code = await generateInviteCode(accountA.accessToken);
    await request(server)
      .post('/families/join')
      .set(auth(accountB.accessToken))
      .send({ inviteCode: code })
      .expect(200);

    await request(server)
      .post('/families/current/transfer')
      .set(auth(accountA.accessToken))
      .send({ userId: accountA.userId })
      .expect(400);
    await request(server)
      .post('/families/current/transfer')
      .set(auth(accountA.accessToken))
      .send({ userId: '999999999999' })
      .expect(404);

    const transferred = await request(server)
      .post('/families/current/transfer')
      .set(auth(accountA.accessToken))
      .send({ userId: accountB.userId })
      .expect(200);
    expect(transferred.body.data).toEqual({ ownerUserId: accountB.userId });

    const users = await request(server)
      .get('/families/current/users')
      .set(auth(accountB.accessToken))
      .expect(200);
    expect(
      users.body.data.find(
        (u: { userId: string }) => u.userId === accountA.userId,
      ),
    ).toMatchObject({ role: 2 });
    expect(
      users.body.data.find(
        (u: { userId: string }) => u.userId === accountB.userId,
      ),
    ).toMatchObject({ role: 1 });

    // 原所有者已降级：不能解散/移除，但仍可邀请（管理者权限）
    await request(server)
      .post('/families/current/dissolve')
      .set(auth(accountA.accessToken))
      .expect(403);
    await request(server)
      .delete(`/families/current/users/${accountB.userId}`)
      .set(auth(accountA.accessToken))
      .expect(403);
    await generateInviteCode(accountA.accessToken);

    // 新所有者移除原所有者
    await request(server)
      .delete(`/families/current/users/${accountA.userId}`)
      .set(auth(accountB.accessToken))
      .expect(200);
    await request(server)
      .get(`/members/${member.id}`)
      .set(auth(accountA.accessToken))
      .expect(403);
    const membersB = await request(server)
      .get('/members')
      .set(auth(accountB.accessToken))
      .expect(200);
    expect(membersB.body.data.map((m: { id: string }) => m.id)).toEqual([
      member.id,
    ]);
  });

  it('加入家庭限制：旧家庭有成员 409、账号上限 409、已加入 409、非法/过期码 400、限流 429', async () => {
    const server = app.getHttpServer();
    const owner = await login();
    const withMember = await login();
    await createMember(withMember.accessToken, { name: '李大妈' });
    const code = await generateInviteCode(owner.accessToken);

    // 旧家庭已有健康成员：提示先处理
    const hasMembers = await request(server)
      .post('/families/join')
      .set(auth(withMember.accessToken))
      .send({ inviteCode: code })
      .expect(409);
    expect(hasMembers.body.code).toBe('FAMILY_HAS_MEMBERS');

    // 拉满 5 个账号（owner + 4 位成员账号）
    for (let i = 0; i < 4; i += 1) {
      const guest = await login();
      await request(server)
        .post('/families/join')
        .set(auth(guest.accessToken))
        .send({ inviteCode: code })
        .expect(200);
    }
    const sixth = await login();
    const full = await request(server)
      .post('/families/join')
      .set(auth(sixth.accessToken))
      .send({ inviteCode: code })
      .expect(409);
    expect(full.body.code).toBe('FAMILY_USER_LIMIT_EXCEEDED');

    // 已在家庭中重复加入
    const already = await request(server)
      .post('/families/join')
      .set(auth(owner.accessToken))
      .send({ inviteCode: code })
      .expect(409);
    expect(already.body.code).toBe('FAMILY_ALREADY_MEMBER');

    // 非法格式与过期邀请码
    const badFormat = await request(server)
      .post('/families/join')
      .set(auth(sixth.accessToken))
      .send({ inviteCode: 'abc' })
      .expect(400);
    expect(badFormat.body.code).toBe('FAMILY_INVITE_INVALID');

    const expiredOwner = await login();
    let expiredCode = '000000';
    for (let i = 0; i < 20; i += 1) {
      const candidate = String(
        100000 + Math.floor(Math.random() * 900000),
      );
      const exists = await prisma.family.findUnique({
        where: { inviteCode: candidate },
      });
      if (!exists) {
        expiredCode = candidate;
        break;
      }
    }
    const expiredFamilyId = (
      await prisma.familyUser.findUnique({
        where: { userId: BigInt(expiredOwner.userId) },
      })
    )?.familyId as bigint;
    await prisma.family.update({
      where: { id: expiredFamilyId },
      data: {
        inviteCode: expiredCode,
        inviteCodeExpiresAt: new Date(Date.now() - 60_000),
      },
    });
    const expired = await request(server)
      .post('/families/join')
      .set(auth(sixth.accessToken))
      .send({ inviteCode: expiredCode })
      .expect(400);
    expect(expired.body.code).toBe('FAMILY_INVITE_INVALID');

    // 限流：同一账号连续尝试超过 10 次返回 429
    const brute = await login();
    for (let i = 0; i < 10; i += 1) {
      await request(server)
        .post('/families/join')
        .set(auth(brute.accessToken))
        .send({ inviteCode: expiredCode })
        .expect(400);
    }
    const limited = await request(server)
      .post('/families/join')
      .set(auth(brute.accessToken))
      .send({ inviteCode: expiredCode })
      .expect(429);
    expect(limited.body.code).toBe('FAMILY_JOIN_RATE_LIMITED');
  }, 20000);

  it('解散家庭：冷静期内可取消；到期后惰性收尾软删全部数据并自动进入个人新家庭', async () => {
    const server = app.getHttpServer();
    const owner = await login();
    const memberUser = await login();
    const member = await createMember(owner.accessToken, { name: '王奶奶' });
    const healthItem = await request(server)
      .post(`/members/${member.id}/health-items`)
      .set(auth(owner.accessToken))
      .send({ type: 2, name: '高血压' })
      .expect(201);
    const record = await createRecord(owner.accessToken, member.id);
    const conversation = await request(server)
      .post('/conversations')
      .set(auth(owner.accessToken))
      .send({ member_id: member.id })
      .expect(201);
    const code = await generateInviteCode(owner.accessToken);
    const joined = await request(server)
      .post('/families/join')
      .set(auth(memberUser.accessToken))
      .send({ inviteCode: code })
      .expect(200);
    const oldFamilyId = joined.body.data.id as string;

    const requested = await request(server)
      .post('/families/current/dissolve')
      .set(auth(owner.accessToken))
      .expect(200);
    expect(requested.body.data.dissolveRequestedAt).toBeTruthy();
    const scheduled =
      new Date(requested.body.data.dissolveScheduledAt).getTime() -
      new Date(requested.body.data.dissolveRequestedAt).getTime();
    expect(scheduled).toBe(7 * 24 * 60 * 60 * 1000);

    const current = await request(server)
      .get('/families/current')
      .set(auth(owner.accessToken))
      .expect(200);
    expect(current.body.data.inviteCode).toBeNull();
    expect(current.body.data.dissolveRequestedAt).not.toBeNull();

    // 重复发起幂等
    const again = await request(server)
      .post('/families/current/dissolve')
      .set(auth(owner.accessToken))
      .expect(200);
    expect(again.body.data.dissolveRequestedAt).toBe(
      requested.body.data.dissolveRequestedAt,
    );

    // 冷静期内取消
    const cancelled = await request(server)
      .post('/families/current/dissolve/cancel')
      .set(auth(owner.accessToken))
      .expect(200);
    expect(cancelled.body.data).toEqual({ cancelled: true });
    const cancelAgain = await request(server)
      .post('/families/current/dissolve/cancel')
      .set(auth(owner.accessToken))
      .expect(200);
    expect(cancelAgain.body.data).toEqual({ cancelled: false });
    const afterCancel = await request(server)
      .get('/families/current')
      .set(auth(owner.accessToken))
      .expect(200);
    expect(afterCancel.body.data.dissolveRequestedAt).toBeNull();

    // 再次发起并把发起时间改到 8 天前，下一次请求触发最终收尾
    await request(server)
      .post('/families/current/dissolve')
      .set(auth(owner.accessToken))
      .expect(200);
    await prisma.family.update({
      where: { id: BigInt(oldFamilyId) },
      data: {
        dissolveRequestedAt: new Date(Date.now() - 8 * 24 * 60 * 60 * 1000),
      },
    });

    const newFamily = await request(server)
      .get('/families/current')
      .set(auth(owner.accessToken))
      .expect(200);
    expect(newFamily.body.data.id).not.toBe(oldFamilyId);
    expect(newFamily.body.data).toMatchObject({
      myRole: 1,
      userCount: 1,
      memberCount: 0,
      dissolveRequestedAt: null,
    });

    // 原家庭与全部业务数据软删除
    const oldFamily = await prisma.family.findUnique({
      where: { id: BigInt(oldFamilyId) },
    });
    expect(oldFamily?.deletedAt).not.toBeNull();
    expect(
      (
        await prisma.member.findUnique({ where: { id: BigInt(member.id) } })
      )?.deletedAt,
    ).not.toBeNull();
    expect(
      (
        await prisma.memberHealthItem.findUnique({
          where: { id: BigInt(healthItem.body.data.id as string) },
        })
      )?.deletedAt,
    ).not.toBeNull();
    expect(
      (
        await prisma.record.findUnique({ where: { id: BigInt(record.id) } })
      )?.deletedAt,
    ).not.toBeNull();
    expect(
      (
        await prisma.conversation.findUnique({
          where: { id: BigInt(conversation.body.data.id as string) },
        })
      )?.deletedAt,
    ).not.toBeNull();
    const audit = await prisma.auditLog.findFirst({
      where: {
        action: 'family.dissolve_completed',
        targetId: BigInt(oldFamilyId),
      },
    });
    expect(audit).not.toBeNull();

    // 原成员已软删：404；原成员账号也自动进入新的个人家庭
    await request(server)
      .get(`/members/${member.id}`)
      .set(auth(owner.accessToken))
      .expect(404);
    const memberUserFamily = await request(server)
      .get('/families/current')
      .set(auth(memberUser.accessToken))
      .expect(200);
    expect(memberUserFamily.body.data.id).not.toBe(oldFamilyId);
    expect(memberUserFamily.body.data.memberCount).toBe(0);
    expect(memberUserFamily.body.data.id).not.toBe(newFamily.body.data.id);
  });
});
