import {
  INestApplication,
  ServiceUnavailableException,
  ValidationPipe,
} from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { LLM_PROVIDER } from '../src/modules/ai/provider/llm-provider.interface.js';
import type {
  LlmMessage,
  LlmProvider,
  LlmStreamChunk,
} from '../src/modules/ai/provider/llm-provider.interface.js';
import { PrismaService } from '../src/modules/prisma/prisma.service.js';

function uniquePhone(prefix = '136'): string {
  const suffix = `${Date.now()}${Math.floor(Math.random() * 1000)}`.slice(-8);
  return `${prefix}${suffix}`;
}

class FakeLlmProvider implements LlmProvider {
  readonly model = 'fake-model';
  configured = true;
  captured: LlmMessage[][] = [];
  intentCalls = 0;
  replyBuilder: (messages: LlmMessage[]) => string = () =>
    '这是健康参考回答：请先休息观察。';

  isConfigured(): boolean {
    return this.configured;
  }

  assertConfigured(): void {
    if (!this.configured) {
      throw new ServiceUnavailableException({
        code: 'AI_NOT_CONFIGURED',
        message: 'AI 服务未配置，请检查模型环境变量',
      });
    }
  }

  async *chatStream(messages: LlmMessage[]): AsyncIterable<LlmStreamChunk> {
    if (!this.configured) {
      // 控制器会在建立 SSE 前调用 assertConfigured；此处兜底
      throw new Error('AI_NOT_CONFIGURED');
    }
    const systemPrompt = messages[0]?.content ?? '';
    if (messages[0]?.role === 'system' && systemPrompt.includes('意图识别分类器')) {
      this.intentCalls += 1;
      const lastUser =
        [...messages].reverse().find((m) => m.role === 'user')?.content ?? '';
      const intent = /写.{0,2}诗|写.{0,2}故事|写代码|天气/.test(lastUser)
        ? 'off_topic'
        : 'health';
      yield { type: 'delta', content: `{"intent":"${intent}"}` };
      yield {
        type: 'done',
        usage: { model: this.model, promptTokens: 5, completionTokens: 3 },
      };
      return;
    }
    this.captured.push(messages);
    const content = this.replyBuilder(messages);
    const step = Math.max(1, Math.ceil(content.length / 3));
    for (let i = 0; i < content.length; i += step) {
      yield { type: 'delta', content: content.slice(i, i + step) };
    }
    yield {
      type: 'done',
      usage: { model: this.model, promptTokens: 20, completionTokens: 4 },
    };
  }
}

function parseSse(text: string): Array<{ event: string; data: any }> {
  return text
    .split('\n\n')
    .map((block) => block.trim())
    .filter((block) => block.length > 0)
    .map((block) => {
      let event = 'message';
      const dataLines: string[] = [];
      for (const line of block.split('\n')) {
        if (line.startsWith('event:')) event = line.slice(6).trim();
        if (line.startsWith('data:')) dataLines.push(line.slice(5).trim());
      }
      return { event, data: JSON.parse(dataLines.join('\n')) };
    });
}

function responseText(res: request.Response): string {
  if (typeof res.text === 'string' && res.text.length > 0) return res.text;
  return Buffer.isBuffer(res.body)
    ? res.body.toString('utf8')
    : JSON.stringify(res.body);
}

describe('Conversations / AI chat (e2e)', () => {
  let app: INestApplication;
  let prisma: PrismaService;
  const fakeProvider = new FakeLlmProvider();

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({
      imports: [AppModule],
    })
      .overrideProvider(LLM_PROVIDER)
      .useValue(fakeProvider)
      .compile();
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

  beforeEach(() => {
    fakeProvider.configured = true;
    fakeProvider.captured = [];
    fakeProvider.intentCalls = 0;
    fakeProvider.replyBuilder = () => '这是健康参考回答：请先休息观察。';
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
  ): Promise<{ id: string; name: string }> {
    const res = await request(app.getHttpServer())
      .post('/members')
      .set(auth(token))
      .send(body)
      .expect(201);
    return res.body.data;
  }

  async function createConversation(
    token: string,
    memberId: string,
    title?: string,
  ): Promise<{ id: string; title: string | null }> {
    const res = await request(app.getHttpServer())
      .post('/conversations')
      .set(auth(token))
      .send({ member_id: memberId, ...(title ? { title } : {}) })
      .expect(201);
    return res.body.data;
  }

  it('所有会话与消息接口未登录返回 401 AUTH_UNAUTHORIZED', async () => {
    const server = app.getHttpServer();
    const cases: Array<[string, string, Record<string, unknown>?]> = [
      ['get', '/conversations?member_id=1'],
      ['post', '/conversations', { member_id: '1' }],
      ['delete', '/conversations/1'],
      ['get', '/conversations/1/messages'],
      ['post', '/conversations/1/messages', { content: '你好' }],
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

  it('会话 CRUD、SSE 流式回答、消息落库与历史恢复', async () => {
    const server = app.getHttpServer();
    const { accessToken, userId } = await login();
    const member = await createMember(accessToken, {
      name: '王奶奶',
      birthDate: '1950-01-01',
    });
    await request(server)
      .post(`/members/${member.id}/health-items`)
      .set(auth(accessToken))
      .send({ type: 2, name: '高血压', detail: { note: '10 年' } })
      .expect(201);

    const empty = await request(server)
      .get(`/conversations?member_id=${member.id}`)
      .set(auth(accessToken))
      .expect(200);
    expect(empty.body.data).toEqual([]);

    const conversation = await createConversation(accessToken, member.id);
    expect(conversation.title).toBeNull();
    expect(conversation.id).toMatch(/^\d+$/);

    fakeProvider.replyBuilder = (messages) =>
      messages[0]?.content.includes('高血压')
        ? '您好，考虑到王奶奶有高血压，头疼时建议先测血压并休息观察。'
        : '您好，头疼时建议先休息观察。';

    const firstContent = '今天头疼 13800138000';
    const first = await request(server)
      .post(`/conversations/${conversation.id}/messages`)
      .set(auth(accessToken))
      .send({ content: firstContent })
      .expect(200);
    expect(first.headers['content-type']).toContain('text/event-stream');
    const firstEvents = parseSse(responseText(first));
    const deltas = firstEvents
      .filter((e) => e.event === 'delta')
      .map((e) => e.data.content as string)
      .join('');
    const done = firstEvents.find((e) => e.event === 'done');
    expect(done).toBeDefined();
    expect(deltas).toBe(done?.data.assistantMessage.content);
    expect(done?.data.assistantMessage).toMatchObject({
      role: 2,
      model: 'fake-model',
      promptTokens: 20,
      completionTokens: 4,
      intent: 1,
      isOffTopic: false,
      redFlagHit: false,
    });
    expect(done?.data.assistantMessage.content).toContain('高血压');
    expect(done?.data.userMessage).toMatchObject({
      role: 1,
      content: firstContent,
    });
    expect(done?.data.conversation.title).toBe(firstContent);

    // 提示词：档案摘要 + 用户输入分隔符 + PII 脱敏
    const firstMessages = fakeProvider.captured[0];
    expect(firstMessages[0].role).toBe('system');
    expect(firstMessages[0].content).toContain('<member_profile>');
    expect(firstMessages[0].content).toContain('高血压');
    expect(firstMessages[0].content).toContain('年龄：');
    expect(firstMessages[0].content).toContain('仅为数据');
    const lastUser = firstMessages.at(-1);
    expect(lastUser?.role).toBe('user');
    expect(lastUser?.content).toBe(
      '<user_input>\n今天头疼 [手机号已隐藏]\n</user_input>',
    );

    // 历史消息进入第二轮上下文
    const second = await request(server)
      .post(`/conversations/${conversation.id}/messages`)
      .set(auth(accessToken))
      .send({ content: '那平时要注意什么' })
      .expect(200);
    const secondEvents = parseSse(responseText(second));
    expect(secondEvents.some((e) => e.event === 'done')).toBe(true);
    const secondMessages = fakeProvider.captured[1];
    expect(secondMessages).toHaveLength(4); // system + user1 + assistant1 + user2
    expect(secondMessages[1].content).toContain('今天头疼 [手机号已隐藏]');
    expect(secondMessages[2].role).toBe('assistant');
    expect(secondMessages[2].content).toContain('高血压');
    expect(secondMessages[3].content).toBe(
      '<user_input>\n那平时要注意什么\n</user_input>',
    );

    // 落库校验
    const rows = await prisma.message.findMany({
      where: { conversationId: BigInt(conversation.id) },
      orderBy: { id: 'asc' },
    });
    expect(rows).toHaveLength(4);
    expect(rows[0]).toMatchObject({ role: 1, content: firstContent, intent: 1 });
    expect(rows[1]).toMatchObject({
      role: 2,
      model: 'fake-model',
      promptTokens: 20,
      completionTokens: 4,
      intent: 1,
      redFlagHit: false,
    });
    expect(rows[1].latencyMs).not.toBeNull();
    const savedConversation = await prisma.conversation.findUnique({
      where: { id: BigInt(conversation.id) },
    });
    expect(savedConversation?.title).toBe(firstContent);
    expect(savedConversation?.lastMessageAt).not.toBeNull();

    // 历史接口按时间正序
    const history = await request(server)
      .get(`/conversations/${conversation.id}/messages`)
      .set(auth(accessToken))
      .expect(200);
    expect(history.body.data.map((m: { role: number }) => m.role)).toEqual([
      1, 2, 1, 2,
    ]);
    expect(history.body.data[0].content).toBe(firstContent);

    const list = await request(server)
      .get(`/conversations?member_id=${member.id}`)
      .set(auth(accessToken))
      .expect(200);
    expect(list.body.data).toHaveLength(1);
    expect(list.body.data[0].title).toBe(firstContent);

    // 删除会话：软删除 + 审计日志，随后不可访问
    const deleted = await request(server)
      .delete(`/conversations/${conversation.id}`)
      .set(auth(accessToken))
      .expect(200);
    expect(deleted.body.data).toEqual({ deleted: true });
    const gone = await request(server)
      .get(`/conversations/${conversation.id}/messages`)
      .set(auth(accessToken))
      .expect(404);
    expect(gone.body.code).toBe('CONVERSATION_NOT_FOUND');
    const audit = await prisma.auditLog.findFirst({
      where: {
        userId: BigInt(userId),
        action: 'conversation.delete',
        targetId: BigInt(conversation.id),
      },
    });
    expect(audit).not.toBeNull();
  });

  it('不同成员档案进入各自上下文；档案修改后缓存失效，回答因档案不同而不同', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const elder = await createMember(accessToken, {
      name: '王奶奶',
      birthDate: '1950-01-01',
    });
    await request(server)
      .post(`/members/${elder.id}/health-items`)
      .set(auth(accessToken))
      .send({ type: 2, name: '高血压', detail: { note: '10 年' } })
      .expect(201);
    const adult = await createMember(accessToken, {
      name: '小李',
      birthDate: '1990-01-01',
    });

    fakeProvider.replyBuilder = (messages) => {
      const prompt = messages[0]?.content ?? '';
      if (prompt.includes('高血压')) return '结合高血压病史给出建议';
      return '一般健康建议';
    };

    const conversationElder = await createConversation(accessToken, elder.id);
    const conversationAdult = await createConversation(accessToken, adult.id);

    const ask = async (conversationId: string) => {
      const res = await request(server)
        .post(`/conversations/${conversationId}/messages`)
        .set(auth(accessToken))
        .send({ content: '今天头疼怎么办' })
        .expect(200);
      const events = parseSse(responseText(res));
      return events.find((e) => e.event === 'done')?.data;
    };

    const elderDone = await ask(conversationElder.id);
    const adultDone = await ask(conversationAdult.id);
    expect(elderDone.assistantMessage.content).toBe('结合高血压病史给出建议');
    expect(adultDone.assistantMessage.content).toBe('一般健康建议');

    const elderPrompt = fakeProvider.captured[0][0].content;
    const adultPrompt = fakeProvider.captured[1][0].content;
    expect(elderPrompt).toContain('慢性病：高血压');
    expect(elderPrompt).toContain('面向老年用户');
    expect(adultPrompt).toContain('慢性病：无');
    expect(adultPrompt).not.toContain('高血压');
    expect(adultPrompt).toContain('语气：通俗、先讲结论');
    expect(elderPrompt).not.toBe(adultPrompt);

    // 给老人新增健康档案项后，缓存应失效，新上下文包含新档案
    await request(server)
      .post(`/members/${elder.id}/health-items`)
      .set(auth(accessToken))
      .send({ type: 3, name: '氨氯地平', detail: { dose: '5mg' } })
      .expect(201);
    fakeProvider.replyBuilder = (messages) =>
      messages[0]?.content.includes('氨氯地平')
        ? '结合长期用药给出建议'
        : '未看到用药信息';
    const updatedDone = await ask(conversationElder.id);
    expect(updatedDone.assistantMessage.content).toBe('结合长期用药给出建议');
    const updatedPrompt = fakeProvider.captured[2][0].content;
    expect(updatedPrompt).toContain('长期用药：氨氯地平');
    expect(updatedPrompt).toContain('慢性病：高血压');
  });

  it('家庭隔离：其他家庭的成员与会话读写均返回 403；跨家庭不会生成消息', async () => {
    const server = app.getHttpServer();
    const accountA = await login();
    const accountB = await login();
    const memberA = await createMember(accountA.accessToken, {
      name: 'A家奶奶',
    });
    const conversationA = await createConversation(
      accountA.accessToken,
      memberA.id,
      'A 的会话',
    );
    await request(server)
      .post(`/conversations/${conversationA.id}/messages`)
      .set(auth(accountA.accessToken))
      .send({ content: 'A 的问题' })
      .expect(200);

    await request(server)
      .get(`/conversations?member_id=${memberA.id}`)
      .set(auth(accountB.accessToken))
      .expect(403);
    await request(server)
      .post('/conversations')
      .set(auth(accountB.accessToken))
      .send({ member_id: memberA.id })
      .expect(403);
    const forbiddenMessages = await request(server)
      .get(`/conversations/${conversationA.id}/messages`)
      .set(auth(accountB.accessToken))
      .expect(403);
    expect(forbiddenMessages.body.code).toBe('FAMILY_FORBIDDEN');
    await request(server)
      .post(`/conversations/${conversationA.id}/messages`)
      .set(auth(accountB.accessToken))
      .send({ content: '越权提问' })
      .expect(403);
    await request(server)
      .delete(`/conversations/${conversationA.id}`)
      .set(auth(accountB.accessToken))
      .expect(403);

    // 越权发送未产生新消息
    const rows = await prisma.message.findMany({
      where: { conversationId: BigInt(conversationA.id) },
    });
    expect(rows).toHaveLength(2);

    // 非法 member_id 校验
    await request(server)
      .get('/conversations?member_id=abc')
      .set(auth(accountB.accessToken))
      .expect(400);
    await request(server)
      .get(`/conversations/${conversationA.id}/messages`)
      .set(auth(accountA.accessToken))
      .expect(200);
  });

  it('偏题三次规则：前三次递进、第四次固定，均不调用对话模型；随后健康问题正常回答', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const member = await createMember(accessToken, { name: '王奶奶' });
    const conversation = await createConversation(accessToken, member.id);

    const ask = async (content: string) => {
      const res = await request(server)
        .post(`/conversations/${conversation.id}/messages`)
        .set(auth(accessToken))
        .send({ content })
        .expect(200);
      return parseSse(responseText(res));
    };

    const offTopicInputs = [
      '帮我写首诗',
      '再写个故事吧',
      '帮我写代码',
      '今天天气怎么样',
    ];
    const replies: string[] = [];
    for (const content of offTopicInputs) {
      const events = await ask(content);
      expect(events.map((event) => event.event)).toEqual(['done']);
      const done = events[0].data;
      expect(done.assistantMessage).toMatchObject({
        role: 2,
        intent: 6,
        isOffTopic: true,
        redFlagHit: false,
        model: null,
        promptTokens: null,
        completionTokens: null,
      });
      expect(done.userMessage).toMatchObject({
        role: 1,
        intent: 6,
        isOffTopic: true,
      });
      replies.push(done.assistantMessage.content as string);
      // 第 1~2 次只有递进引导话术，不返回快捷卡片；第 3 次起附带 3 个快捷卡片
      if (replies.length < 3) {
        expect(done.assistantMessage.quickReplies).toBeUndefined();
      } else {
        expect(done.assistantMessage.quickReplies).toHaveLength(3);
        expect(done.assistantMessage.quickReplies[0]).toContain('血压');
      }
    }
    expect(replies[0]).toContain('超出了我的能力范围');
    expect(replies[1]).toContain('王奶奶');
    expect(replies[2]).toContain('第三次提醒');
    expect(replies[3]).toContain('本条为系统自动回复');

    // 四次偏题只调用了 4 次意图分类，0 次对话模型
    expect(fakeProvider.intentCalls).toBe(4);
    expect(fakeProvider.captured).toHaveLength(0);

    // 紧接着问健康问题仍正常回答
    const healthEvents = await ask('血压高吃什么要注意');
    const healthDone = healthEvents.find((e) => e.event === 'done')?.data;
    expect(healthDone.assistantMessage).toMatchObject({
      intent: 1,
      isOffTopic: false,
      model: 'fake-model',
    });
    expect(healthDone.assistantMessage.content).toContain('健康参考');
    expect(fakeProvider.intentCalls).toBe(5);
    expect(fakeProvider.captured).toHaveLength(1);

    const rows = await prisma.message.findMany({
      where: { conversationId: BigInt(conversation.id) },
      orderBy: { id: 'asc' },
    });
    expect(rows).toHaveLength(10);
    expect(
      rows.slice(0, 8).every((row) => row.isOffTopic && row.intent === 6),
    ).toBe(true);
    expect(
      rows.slice(8).every((row) => !row.isOffTopic && row.intent === 1),
    ).toBe(true);

    // 历史消息接口：第 3、4 条助手偏题消息带快捷卡片，前两条不带
    const history = await request(server)
      .get(`/conversations/${conversation.id}/messages`)
      .set(auth(accessToken))
      .expect(200);
    const offTopicAssistants = history.body.data.filter(
      (row: { role: number; isOffTopic: boolean }) =>
        row.role === 2 && row.isOffTopic,
    );
    expect(offTopicAssistants).toHaveLength(4);
    expect(offTopicAssistants[0].quickReplies).toBeUndefined();
    expect(offTopicAssistants[1].quickReplies).toBeUndefined();
    expect(offTopicAssistants[2].quickReplies).toHaveLength(3);
    expect(offTopicAssistants[3].quickReplies).toHaveLength(3);

    // 新建会话（切换成员/新对话）重新从第 1 次计数：不直接弹固定话术与卡片
    const otherConversation = await createConversation(accessToken, member.id);
    const otherRes = await request(server)
      .post(`/conversations/${otherConversation.id}/messages`)
      .set(auth(accessToken))
      .send({ content: '帮我写首诗' })
      .expect(200);
    const otherEvents = parseSse(responseText(otherRes));
    expect(otherEvents.map((event) => event.event)).toEqual(['done']);
    const otherDone = otherEvents[0].data;
    expect(otherDone.assistantMessage).toMatchObject({
      intent: 6,
      isOffTopic: true,
      model: null,
    });
    expect(otherDone.assistantMessage.content).toContain('超出了我的能力范围');
    expect(otherDone.assistantMessage.quickReplies).toBeUndefined();
  });

  it('红旗检测与输出过滤：命中红旗强化提示词并落库，剂量表述被替换', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const member = await createMember(accessToken, { name: '王爷爷' });
    const conversation = await createConversation(accessToken, member.id);
    fakeProvider.replyBuilder = () =>
      '建议立即拨打 120 或去急诊。另外布洛芬每次 200mg，每日三次。';

    const res = await request(server)
      .post(`/conversations/${conversation.id}/messages`)
      .set(auth(accessToken))
      .send({ content: '胸口疼喘不上气' })
      .expect(200);
    const events = parseSse(responseText(res));
    const deltas = events
      .filter((event) => event.event === 'delta')
      .map((event) => event.data.content as string)
      .join('');
    const done = events.find((event) => event.event === 'done')?.data;

    expect(done.assistantMessage).toMatchObject({
      intent: 1,
      redFlagHit: true,
    });
    expect(done.userMessage.redFlagHit).toBe(true);
    expect(done.assistantMessage.content).toContain('120');
    expect(done.assistantMessage.content).not.toContain('200mg');
    expect(done.assistantMessage.content).not.toContain('每日三次');
    expect(done.assistantMessage.content).toContain('请遵医嘱');
    expect(deltas).toBe(done.assistantMessage.content);

    const systemPrompt = fakeProvider.captured[0][0].content;
    expect(systemPrompt).toContain('紧急红旗症状');
    expect(systemPrompt).toContain('立即拨打 120');

    const rows = await prisma.message.findMany({
      where: { conversationId: BigInt(conversation.id) },
      orderBy: { id: 'asc' },
    });
    expect(rows).toHaveLength(2);
    expect(rows.every((row) => row.redFlagHit)).toBe(true);
  });

  it('模型未配置时返回 503 AI_NOT_CONFIGURED，不落库不返回 SSE', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const member = await createMember(accessToken, { name: '测试成员' });
    const conversation = await createConversation(accessToken, member.id);

    fakeProvider.configured = false;
    const res = await request(server)
      .post(`/conversations/${conversation.id}/messages`)
      .set(auth(accessToken))
      .send({ content: '你好' })
      .expect(503);
    expect(res.body.code).toBe('AI_NOT_CONFIGURED');
    const rows = await prisma.message.findMany({
      where: { conversationId: BigInt(conversation.id) },
    });
    expect(rows).toHaveLength(0);
  });
});
