import { createHash } from 'node:crypto';
import { INestApplication, ValidationPipe } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { PrismaService } from '../src/modules/prisma/prisma.service.js';
import { buildFakeOcrRawResult } from '../src/modules/ocr/ocr-fake-recognizer.js';
import { OcrRecognizerService } from '../src/modules/ocr/ocr-recognizer.service.js';
import { OCR_STATUS_FAILED, OCR_STATUS_SUCCESS } from '../src/modules/ocr/ocr.types.js';

function uniquePhone(): string {
  const suffix = `${Date.now()}${Math.floor(Math.random() * 1000)}`.slice(-8);
  return `137${suffix}`;
}

describe('Files & OCR tasks (e2e)', () => {
  let app: INestApplication;
  let prisma: PrismaService;

  beforeAll(async () => {
    // 各 e2e 测试文件并行时可能各自启动 Worker，用独立队列名避免互相抢任务
    process.env.OCR_QUEUE_NAME = `ocr-e2e-${process.pid}-${Date.now()}`;
    const moduleRef = await Test.createTestingModule({
      imports: [AppModule],
    })
      // e2e 用确定性假识别结果验证 上传→队列→Worker→标准化→确认保存 全链路；
      // 真实模型调用在单元测试（mock LLM）与手工冒烟中验证，避免自动化测试依赖外部 API
      .overrideProvider(OcrRecognizerService)
      .useValue({
        recognize: async (input: { recordType: number }) =>
          buildFakeOcrRawResult(input.recordType),
      })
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

    // 保证假识别结果用到的三个标准指标存在（兼容未跑 seed 的测试库）
    const metricSeeds = [
      {
        code: 'HGB',
        name: '血红蛋白',
        aliases: ['血红蛋白', '血色素', 'HGB'],
        category: '血常规',
        defaultUnit: 'g/L',
        conversions: { 'g/L': 1, 'g/dL': 10 },
        refRules: [
          {
            sex: 'female',
            ageMin: 18,
            ageMax: 150,
            min: 115,
            max: 150,
            text: '115–150',
          },
          {
            sex: 'male',
            ageMin: 18,
            ageMax: 150,
            min: 130,
            max: 175,
            text: '130–175',
          },
        ],
      },
      {
        code: 'WBC',
        name: '白细胞计数',
        aliases: ['白细胞', 'WBC'],
        category: '血常规',
        defaultUnit: '10^9/L',
        conversions: {},
        refRules: [
          { sex: 'all', ageMin: 18, ageMax: 150, min: 3.5, max: 9.5, text: '3.5–9.5' },
        ],
      },
      {
        code: 'PLT',
        name: '血小板计数',
        aliases: ['血小板', 'PLT'],
        category: '血常规',
        defaultUnit: '10^9/L',
        conversions: {},
        refRules: [
          { sex: 'all', ageMin: 18, ageMax: 150, min: 125, max: 350, text: '125–350' },
        ],
      },
    ];
    for (const seed of metricSeeds) {
      const existing = await prisma.metric.findUnique({
        where: { code: seed.code },
      });
      if (!existing) {
        await prisma.metric.create({ data: seed });
      }
    }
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

  async function uploadFile(
    token: string,
    memberId: string,
    fileName: string,
    mime: string,
    content: Buffer,
  ) {
    const ticket = await request(app.getHttpServer())
      .post('/files/upload-ticket')
      .set(auth(token))
      .send({ member_id: memberId, file_name: fileName, mime })
      .expect(201);
    const data = ticket.body.data as {
      ossKey: string;
      uploadUrl: string;
      mime: string;
      expiresInSeconds: number;
      maxSizeBytes: number;
    };
    const put = await fetch(data.uploadUrl, {
      method: 'PUT',
      headers: { 'Content-Type': data.mime },
      body: content,
    });
    expect(put.status).toBe(200);

    const completed = await request(app.getHttpServer())
      .post('/files/complete')
      .set(auth(token))
      .send({ member_id: memberId, oss_key: data.ossKey })
      .expect(201);
    return { ticket: data, file: completed.body.data as Record<string, unknown> };
  }

  async function waitTask(
    token: string,
    taskId: string,
    timeoutMs = 15000,
  ): Promise<Record<string, unknown>> {
    const started = Date.now();
    while (Date.now() - started < timeoutMs) {
      const res = await request(app.getHttpServer())
        .get(`/ocr/tasks/${taskId}`)
        .set(auth(token))
        .expect(200);
      const task = res.body.data as Record<string, unknown>;
      if (
        task.status === OCR_STATUS_SUCCESS ||
        task.status === OCR_STATUS_FAILED
      ) {
        return task;
      }
      await new Promise((resolve) => setTimeout(resolve, 150));
    }
    throw new Error('等待识别任务超时');
  }

  it('文件/识别接口未登录返回 401 AUTH_UNAUTHORIZED', async () => {
    const server = app.getHttpServer();
    const cases: Array<[string, string, Record<string, unknown>?]> = [
      ['post', '/files/upload-ticket', { member_id: '1', file_name: 'a.pdf' }],
      ['post', '/files/complete', { member_id: '1', oss_key: 'x' }],
      ['post', '/ocr/tasks', { member_id: '1', file_ids: ['1'], record_type: 1 }],
      ['get', '/ocr/tasks/1'],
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

  it('直传上传全流程：凭证 → PUT 到对象存储 → 确认上传返回元数据与 SHA-256', async () => {
    const { accessToken } = await login();
    const member = await createMember(accessToken, {
      name: '上传测试',
      gender: 2,
      birthDate: '1985-01-01',
    });
    const content = Buffer.from('fake-pdf-content-张三体检报告');
    const { ticket, file } = await uploadFile(
      accessToken,
      member.id,
      '体检报告.pdf',
      'application/pdf',
      content,
    );

    expect(ticket.ossKey).toMatch(
      new RegExp(`^uploads/\\d+/${member.id}/[0-9a-f-]{36}\\.pdf$`),
    );
    expect(ticket).toMatchObject({
      method: 'PUT',
      mime: 'application/pdf',
      expiresInSeconds: 900,
      maxSizeBytes: 10 * 1024 * 1024,
    });
    expect(ticket.uploadUrl).toContain(ticket.ossKey);
    expect(file).toMatchObject({
      ossKey: ticket.ossKey,
      mime: 'application/pdf',
      sizeBytes: content.length,
      sha256: createHash('sha256').update(content).digest('hex'),
    });
    expect(file.id).toMatch(/^\d+$/);

    const row = await prisma.file.findUnique({
      where: { id: BigInt(file.id as string) },
    });
    expect(row?.ossKey).toBe(ticket.ossKey);
    expect(row?.recordId).toBeNull();
  });

  it('上传校验：不支持的格式、超过 10MB、伪造对象键、未上传完成', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const member = await createMember(accessToken, { name: '校验成员' });

    await request(server)
      .post('/files/upload-ticket')
      .set(auth(accessToken))
      .send({ member_id: member.id, file_name: 'virus.exe' })
      .expect(400)
      .expect((res) => expect(res.body.code).toBe('FILE_TYPE_NOT_ALLOWED'));

    await request(server)
      .post('/files/upload-ticket')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        file_name: 'big.pdf',
        size_bytes: 10 * 1024 * 1024 + 1,
      })
      .expect(400)
      .expect((res) => expect(res.body.code).toBe('FILE_TOO_LARGE'));

    await request(server)
      .post('/files/complete')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        oss_key: 'uploads/3/1/0f7e0c1a-1111-4222-8333-444455556666.pdf',
      })
      .expect(400)
      .expect((res) => expect(res.body.code).toBe('FILE_INVALID_KEY'));

    // 申请了凭证但没 PUT：complete 应拒绝
    const ticket = await request(server)
      .post('/files/upload-ticket')
      .set(auth(accessToken))
      .send({ member_id: member.id, file_name: 'not-uploaded.pdf' })
      .expect(201);
    await request(server)
      .post('/files/complete')
      .set(auth(accessToken))
      .send({ member_id: member.id, oss_key: ticket.body.data.ossKey })
      .expect(400)
      .expect((res) => expect(res.body.code).toBe('FILE_NOT_UPLOADED'));
  });

  it('OCR 体检报告任务：假识别结果经 Worker 标准化（词典匹配/参考范围/置信度）', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const member = await createMember(accessToken, {
      name: '识别妈妈',
      gender: 2,
      birthDate: '1985-01-01',
    });
    const content = Buffer.from('\x89PNG fake image bytes');
    const { file } = await uploadFile(
      accessToken,
      member.id,
      'photo.png',
      'image/png',
      content,
    );

    const created = await request(server)
      .post('/ocr/tasks')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        file_ids: [file.id],
        record_type: 1,
      })
      .expect(201);
    expect(created.body.data).toMatchObject({
      memberId: member.id,
      recordType: 1,
      result: null,
    });
    const taskId = created.body.data.id as string;

    const task = await waitTask(accessToken, taskId);
    expect(task.status).toBe(OCR_STATUS_SUCCESS);
    const result = task.result as {
      recordType: number;
      title: string;
      occurredAt: string;
      facility: string;
      items: Array<Record<string, unknown>>;
      fieldConfidence: Record<string, number>;
    };
    expect(result).toMatchObject({
      recordType: 1,
      title: '体检报告（示例）',
      occurredAt: '2026-06-01',
      facility: '示例医院',
    });
    expect(result.items).toHaveLength(3);
    expect(result.items[0]).toMatchObject({
      rawName: '血红蛋白',
      name: '血红蛋白',
      category: '血常规',
      valueNum: 100,
      unit: 'g/L',
      refMin: 115,
      refMax: 150,
      flag: 2,
      confidence: 0.92,
    });
    expect(result.items[0]?.metricId).toMatch(/^\d+$/);
    expect(result.items[1]).toMatchObject({
      rawName: '白细胞',
      name: '白细胞计数',
      valueNum: 5.2,
      flag: 0,
      confidence: 0.62,
    });
    expect(result.items[2]).toMatchObject({
      name: '血小板计数',
      flag: 0,
      confidence: 0.88,
    });

    // 确认页修正后保存为记录（source=1 拍照识别）
    const saveItems = result.items.map((item) => ({
      metricId: item.metricId,
      rawName: item.rawName,
      name: item.name,
      category: item.category,
      valueNum: item.valueNum,
      valueText: item.valueText,
      unit: item.unit,
      refMin: item.refMin,
      refMax: item.refMax,
      refText: item.refText,
    }));
    const saved = await request(server)
      .post('/records')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        type: 1,
        title: result.title,
        occurredAt: result.occurredAt,
        facility: result.facility,
        source: 1,
        items: saveItems,
      })
      .expect(201);
    expect(saved.body.data).toMatchObject({ source: 1, status: 2 });
    expect(saved.body.data.items).toHaveLength(3);
    expect(saved.body.data.items[0]).toMatchObject({
      name: '血红蛋白',
      valueNum: 100,
      flag: 2,
    });
  });

  it('OCR 就诊记录任务：字段与置信度返回，支持 Word 文件上传', async () => {
    const server = app.getHttpServer();
    const { accessToken } = await login();
    const member = await createMember(accessToken, { name: '就诊记录成员' });
    const content = Buffer.from('PK fake docx bytes');
    const { file } = await uploadFile(
      accessToken,
      member.id,
      '就诊记录.docx',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      content,
    );
    expect(file.mime).toBe(
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    );

    const created = await request(server)
      .post('/ocr/tasks')
      .set(auth(accessToken))
      .send({
        member_id: member.id,
        file_ids: [file.id],
        record_type: 2,
      })
      .expect(201);
    const task = await waitTask(accessToken, created.body.data.id as string);
    expect(task.status).toBe(OCR_STATUS_SUCCESS);
    const result = task.result as {
      recordType: number;
      facility: string;
      department: string;
      doctor: string;
      diagnosis: string;
      extra: Record<string, unknown>;
      fieldConfidence: Record<string, number>;
      items: unknown[];
    };
    expect(result).toMatchObject({
      recordType: 2,
      facility: '示例医院',
      department: '内科',
      doctor: '张医生',
      diagnosis: '上呼吸道感染，多休息多喝水',
      extra: { prescription: '示例药物', fee: '128' },
    });
    expect(result.fieldConfidence.doctor).toBeCloseTo(0.66);
    expect(result.items).toEqual([]);
  });

  it('OCR 任务校验与家庭隔离：非法类型/文件、越权访问均被拒绝', async () => {
    const server = app.getHttpServer();
    const accountA = await login();
    const accountB = await login();
    const memberA = await createMember(accountA.accessToken, { name: 'A家成员' });
    const memberB = await createMember(accountB.accessToken, { name: 'B家成员' });

    const { file: fileA } = await uploadFile(
      accountA.accessToken,
      memberA.id,
      'report.pdf',
      'application/pdf',
      Buffer.from('a pdf'),
    );

    // 非法 record_type / 空 file_ids
    await request(server)
      .post('/ocr/tasks')
      .set(auth(accountA.accessToken))
      .send({ member_id: memberA.id, file_ids: [fileA.id], record_type: 3 })
      .expect(400);
    await request(server)
      .post('/ocr/tasks')
      .set(auth(accountA.accessToken))
      .send({ member_id: memberA.id, file_ids: [], record_type: 1 })
      .expect(400);

    // 不存在的文件
    await request(server)
      .post('/ocr/tasks')
      .set(auth(accountA.accessToken))
      .send({ member_id: memberA.id, file_ids: ['999999999999'], record_type: 1 })
      .expect(400)
      .expect((res) => expect(res.body.code).toBe('OCR_FILE_NOT_FOUND'));

    const created = await request(server)
      .post('/ocr/tasks')
      .set(auth(accountA.accessToken))
      .send({ member_id: memberA.id, file_ids: [fileA.id], record_type: 1 })
      .expect(201);
    const taskId = created.body.data.id as string;
    await waitTask(accountA.accessToken, taskId);

    // B 用 A 的 member_id / 文件 / 任务均被拒绝
    await request(server)
      .post('/files/upload-ticket')
      .set(auth(accountB.accessToken))
      .send({ member_id: memberA.id, file_name: 'x.pdf' })
      .expect(403);
    await request(server)
      .post('/ocr/tasks')
      .set(auth(accountB.accessToken))
      .send({ member_id: memberA.id, file_ids: [fileA.id], record_type: 1 })
      .expect(403);
    await request(server)
      .post('/ocr/tasks')
      .set(auth(accountB.accessToken))
      .send({ member_id: memberB.id, file_ids: [fileA.id], record_type: 1 })
      .expect(403)
      .expect((res) => expect(res.body.code).toBe('FAMILY_FORBIDDEN'));
    await request(server)
      .get(`/ocr/tasks/${taskId}`)
      .set(auth(accountB.accessToken))
      .expect(403)
      .expect((res) => expect(res.body.code).toBe('FAMILY_FORBIDDEN'));

    await request(server)
      .get('/ocr/tasks/999999999999')
      .set(auth(accountA.accessToken))
      .expect(404);
    await request(server)
      .get('/ocr/tasks/abc')
      .set(auth(accountA.accessToken))
      .expect(404);
  });
});
