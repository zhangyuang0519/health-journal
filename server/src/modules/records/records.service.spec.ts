import { Prisma } from '../../generated/prisma/client.js';
import { parseDateOnly } from '../members/member-date.js';
import type { PrismaService } from '../prisma/prisma.service.js';
import { RecordsService, parseOccurredAt } from './records.service.js';

const NOW = new Date('2026-06-01T01:00:00.000Z');
const BIRTH = parseDateOnly('1985-01-01');

function makeRecordRow(overrides: Record<string, unknown> = {}) {
  return {
    id: 9n,
    memberId: 1n,
    type: 1,
    title: '体检',
    occurredAt: new Date('2026-06-01T01:00:00.000Z'),
    facility: null,
    department: null,
    doctor: null,
    diagnosis: null,
    notes: null,
    source: 2,
    status: 2,
    extra: null,
    createdBy: 7n,
    createdAt: NOW,
    updatedAt: NOW,
    deletedAt: null,
    ...overrides,
  };
}

function makeItemRow(overrides: Record<string, unknown> = {}) {
  return {
    id: 11n,
    recordId: 9n,
    metricId: null,
    rawName: null,
    name: '血红蛋白',
    category: null,
    valueNum: null,
    valueText: null,
    unit: null,
    refMin: null,
    refMax: null,
    refText: null,
    flag: null,
    confidence: null,
    createdAt: NOW,
    updatedAt: NOW,
    ...overrides,
  };
}

function makeOwnedRecord(overrides: Record<string, unknown> = {}) {
  return {
    ...makeRecordRow(overrides),
    items: [makeItemRow()],
    member: { id: 1n, familyId: 3n, gender: 2, birthDate: BIRTH },
  };
}

const HGB_METRIC = {
  id: 1n,
  code: 'HGB',
  name: '血红蛋白',
  aliases: [],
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
  createdAt: NOW,
  updatedAt: NOW,
};

function makePrisma() {
  const prisma = {
    record: {
      findMany: vi.fn(),
      findUnique: vi.fn(),
      create: vi.fn(),
      update: vi.fn(),
    },
    recordItem: { create: vi.fn() },
    metric: { findMany: vi.fn().mockResolvedValue([]) },
    auditLog: { create: vi.fn() },
    $transaction: vi.fn(async (fn: (tx: typeof prisma) => unknown) =>
      fn(prisma),
    ),
  };
  return prisma;
}

function makeService() {
  const prisma = makePrisma();
  const service = new RecordsService(prisma as unknown as PrismaService);
  return { prisma, service };
}

describe('parseOccurredAt', () => {
  it('日期格式存为 UTC 零点，ISO 时间保持原值', () => {
    expect(parseOccurredAt('2026-06-01').toISOString()).toBe(
      '2026-06-01T00:00:00.000Z',
    );
    expect(parseOccurredAt('2026-06-01T09:30:00+08:00').toISOString()).toBe(
      '2026-06-01T01:30:00.000Z',
    );
  });

  it('非法日期/格式抛 400 RECORD_INVALID_TIME', () => {
    expect(() => parseOccurredAt('2026-02-30')).toThrow(
      /时间不是有效日期/,
    );
    expect(() => parseOccurredAt('not-a-date')).toThrow(/时间格式不正确/);
    expect(() => parseOccurredAt('1800-01-01')).toThrow(/时间超出可记录范围/);
  });
});

describe('RecordsService', () => {
  describe('listByMember', () => {
    it('按成员、类型与北京时间日期范围过滤，按时间倒序', async () => {
      const { prisma, service } = makeService();
      prisma.record.findMany.mockResolvedValue([
        { ...makeRecordRow(), items: [makeItemRow()] },
      ]);

      const result = await service.listByMember(1n, {
        type: 1,
        from: '2026-01-01',
        to: '2026-12-31',
      });

      expect(prisma.record.findMany).toHaveBeenCalledWith({
        where: {
          memberId: 1n,
          deletedAt: null,
          type: 1,
          occurredAt: {
            gte: new Date('2026-01-01T00:00:00+08:00'),
            lte: new Date('2026-12-31T23:59:59.999+08:00'),
          },
        },
        include: { items: { orderBy: { id: 'asc' } } },
        orderBy: [{ occurredAt: 'desc' }, { id: 'desc' }],
      });
      expect(result).toHaveLength(1);
      expect(result[0]?.id).toBe('9');
      expect(result[0]?.items[0]?.id).toBe('11');
    });

    it('日期非法或起止倒置抛 400', async () => {
      const { prisma, service } = makeService();
      await expect(
        service.listByMember(1n, { from: '2026-02-30' }),
      ).rejects.toMatchObject({
        response: { code: 'RECORD_INVALID_DATE_RANGE' },
      });
      await expect(
        service.listByMember(1n, { from: '2026-12-31', to: '2026-01-01' }),
      ).rejects.toMatchObject({
        response: { code: 'RECORD_INVALID_DATE_RANGE' },
      });
      expect(prisma.record.findMany).not.toHaveBeenCalled();
    });
  });

  describe('getOwned', () => {
    it('不存在/已删除 404 RECORD_NOT_FOUND', async () => {
      const { prisma, service } = makeService();
      prisma.record.findUnique.mockResolvedValue(null);
      await expect(service.getOwned(3n, 9n)).rejects.toMatchObject({
        response: { code: 'RECORD_NOT_FOUND' },
      });

      prisma.record.findUnique.mockResolvedValue(
        makeOwnedRecord({ deletedAt: NOW }),
      );
      await expect(service.getOwned(3n, 9n)).rejects.toMatchObject({
        response: { code: 'RECORD_NOT_FOUND' },
      });
    });

    it('其他家庭访问 403 FAMILY_FORBIDDEN', async () => {
      const { prisma, service } = makeService();
      prisma.record.findUnique.mockResolvedValue(makeOwnedRecord());
      await expect(service.getOwned(999n, 9n)).rejects.toMatchObject({
        response: { code: 'FAMILY_FORBIDDEN' },
      });
    });
  });

  describe('create', () => {
    it('体检报告写入标准化指标项、source=2、status=2，并解析单位换算与 flag', async () => {
      const { prisma, service } = makeService();
      prisma.metric.findMany.mockResolvedValue([HGB_METRIC]);
      prisma.record.create.mockResolvedValue({
        ...makeRecordRow(),
        items: [makeItemRow({ metricId: 1n, valueNum: 10 })],
      });

      const created = await service.create(
        { id: 1n, gender: 2, birthDate: BIRTH },
        7n,
        {
          member_id: '1',
          type: 1,
          title: '体检',
          occurredAt: '2026-06-01T09:00:00+08:00',
          items: [
            { metricId: '1', valueNum: 10, unit: 'g/dL' },
            { name: '自定义项', valueText: '阴性' },
          ],
        },
      );

      expect(prisma.metric.findMany).toHaveBeenCalledWith({
        where: { id: { in: [1n] } },
      });
      const args = prisma.record.create.mock.calls[0]?.[0] as {
        data: Record<string, unknown>;
      };
      expect(args.data).toMatchObject({
        memberId: 1n,
        type: 1,
        title: '体检',
        occurredAt: new Date('2026-06-01T01:00:00.000Z'),
        source: 2,
        status: 2,
        createdBy: 7n,
      });
      const items = (args.data.items as { create: unknown[] }).create;
      expect(items[0]).toEqual({
        metricId: 1n,
        rawName: '血红蛋白',
        name: '血红蛋白',
        category: '血常规',
        valueNum: 100,
        valueText: null,
        unit: 'g/L',
        refMin: 115,
        refMax: 150,
        refText: '115–150',
        flag: 2,
      });
      expect(items[1]).toMatchObject({
        metricId: null,
        name: '自定义项',
        valueText: '阴性',
        flag: null,
      });
      expect(created.items[0]?.metricId).toBe(1n);
    });

    it('就诊记录不接受指标项，体检报告必须至少一项指标', async () => {
      const { prisma, service } = makeService();
      const member = { id: 1n, gender: 2, birthDate: BIRTH };
      await expect(
        service.create(member, 7n, {
          member_id: '1',
          type: 2,
          occurredAt: '2026-06-01',
          items: [{ name: 'X', valueNum: 1 }],
        }),
      ).rejects.toMatchObject({
        response: { code: 'RECORD_ITEMS_NOT_ALLOWED' },
      });
      await expect(
        service.create(member, 7n, {
          member_id: '1',
          type: 1,
          occurredAt: '2026-06-01',
        }),
      ).rejects.toMatchObject({
        response: { code: 'RECORD_ITEMS_REQUIRED' },
      });
      expect(prisma.record.create).not.toHaveBeenCalled();
    });

    it('指标 id 不存在时抛 400 RECORD_METRIC_NOT_FOUND', async () => {
      const { prisma, service } = makeService();
      prisma.metric.findMany.mockResolvedValue([]);
      await expect(
        service.create(
          { id: 1n, gender: 2, birthDate: BIRTH },
          7n,
          {
            member_id: '1',
            type: 4,
            occurredAt: '2026-06-01',
            items: [{ metricId: '999', valueNum: 1 }],
          },
        ),
      ).rejects.toMatchObject({
        response: { code: 'RECORD_METRIC_NOT_FOUND' },
      });
    });

    it('extra 过大/非对象与时间非法均抛 400', async () => {
      const { service } = makeService();
      const member = { id: 1n, gender: 2, birthDate: BIRTH };
      await expect(
        service.create(member, 7n, {
          member_id: '1',
          type: 2,
          occurredAt: '2026-06-01',
          extra: { note: 'x'.repeat(4100) },
        }),
      ).rejects.toMatchObject({
        response: { code: 'RECORD_EXTRA_TOO_LARGE' },
      });
      await expect(
        service.create(member, 7n, {
          member_id: '1',
          type: 2,
          occurredAt: '2026-06-01',
          extra: [] as unknown as Record<string, unknown>,
        }),
      ).rejects.toMatchObject({
        response: { code: 'RECORD_INVALID_EXTRA' },
      });
      await expect(
        service.create(member, 7n, {
          member_id: '1',
          type: 2,
          occurredAt: '2026-02-30',
        }),
      ).rejects.toMatchObject({
        response: { code: 'RECORD_INVALID_TIME' },
      });
    });
  });

  describe('update', () => {
    it('只更新传入字段；传入 items 时整体替换', async () => {
      const { prisma, service } = makeService();
      prisma.record.findUnique.mockResolvedValue(makeOwnedRecord());
      prisma.metric.findMany.mockResolvedValue([HGB_METRIC]);
      prisma.record.update.mockResolvedValue({
        ...makeRecordRow({ notes: '复查' }),
        items: [],
      });

      await service.update(3n, 9n, {
        notes: '复查',
        occurredAt: '2026-06-02',
        items: [{ metricId: '1', valueNum: 120 }],
      });

      const args = prisma.record.update.mock.calls[0]?.[0] as {
        data: Record<string, unknown>;
      };
      expect(args.data.notes).toBe('复查');
      expect(args.data.occurredAt).toEqual(new Date('2026-06-02T00:00:00.000Z'));
      const items = args.data.items as {
        deleteMany: Record<string, unknown>;
        create: unknown[];
      };
      expect(items.deleteMany).toEqual({});
      expect(items.create[0]).toMatchObject({
        metricId: 1n,
        valueNum: 120,
        flag: 0,
      });
    });

    it('空更新不写库；非指标类型传 items 抛 400', async () => {
      const { prisma, service } = makeService();
      const existing = makeOwnedRecord();
      prisma.record.findUnique.mockResolvedValue(existing);
      const result = await service.update(3n, 9n, {});
      expect(result).toBe(existing);
      expect(prisma.record.update).not.toHaveBeenCalled();

      prisma.record.findUnique.mockResolvedValue(
        makeOwnedRecord({ type: 2 }),
      );
      await expect(
        service.update(3n, 9n, { items: [{ name: 'X', valueNum: 1 }] }),
      ).rejects.toMatchObject({
        response: { code: 'RECORD_ITEMS_NOT_ALLOWED' },
      });
    });

    it('extra 传 null 写入 DbNull', async () => {
      const { prisma, service } = makeService();
      prisma.record.findUnique.mockResolvedValue(makeOwnedRecord());
      prisma.record.update.mockResolvedValue({
        ...makeRecordRow(),
        items: [],
      });
      await service.update(3n, 9n, { extra: null });
      const args = prisma.record.update.mock.calls[0]?.[0] as {
        data: Record<string, unknown>;
      };
      expect(args.data.extra).toBe(Prisma.DbNull);
    });
  });

  describe('addItem / confirm', () => {
    it('追加指标项：标准化后写入并关联记录', async () => {
      const { prisma, service } = makeService();
      prisma.record.findUnique.mockResolvedValue(makeOwnedRecord({ type: 4 }));
      prisma.metric.findMany.mockResolvedValue([HGB_METRIC]);
      prisma.recordItem.create.mockResolvedValue(
        makeItemRow({ metricId: 1n, valueNum: 130 }),
      );

      const item = await service.addItem(3n, 9n, {
        metricId: '1',
        valueNum: 130,
      });

      const args = prisma.recordItem.create.mock.calls[0]?.[0] as {
        data: Record<string, unknown>;
      };
      expect(args.data).toMatchObject({
        recordId: 9n,
        metricId: 1n,
        valueNum: 130,
        flag: 0,
      });
      expect(item.id).toBe(11n);
    });

    it('确认记录：已确认时不写库，未确认时更新为 2', async () => {
      const { prisma, service } = makeService();
      const confirmed = makeOwnedRecord({ status: 2 });
      prisma.record.findUnique.mockResolvedValue(confirmed);
      expect(await service.confirm(3n, 9n)).toBe(confirmed);
      expect(prisma.record.update).not.toHaveBeenCalled();

      prisma.record.findUnique.mockResolvedValue(
        makeOwnedRecord({ status: 1 }),
      );
      prisma.record.update.mockResolvedValue({
        ...makeRecordRow({ status: 2 }),
        items: [],
      });
      await service.confirm(3n, 9n);
      expect(prisma.record.update).toHaveBeenCalledWith({
        where: { id: 9n },
        data: { status: 2 },
        include: { items: { orderBy: { id: 'asc' } } },
      });
    });
  });

  describe('softDelete', () => {
    it('软删除并写审计日志 record.delete', async () => {
      const { prisma, service } = makeService();
      prisma.record.findUnique.mockResolvedValue(makeOwnedRecord());

      await service.softDelete(3n, 9n, {
        userId: 7n,
        ip: '10.0.0.1',
        ua: 'ua',
      });

      expect(prisma.record.update).toHaveBeenCalledWith({
        where: { id: 9n },
        data: { deletedAt: expect.any(Date) as Date },
      });
      expect(prisma.auditLog.create).toHaveBeenCalledWith({
        data: {
          userId: 7n,
          action: 'record.delete',
          targetType: 'record',
          targetId: 9n,
          ip: '10.0.0.1',
          ua: 'ua',
        },
      });
    });

    it('记录不存在时不写库', async () => {
      const { prisma, service } = makeService();
      prisma.record.findUnique.mockResolvedValue(null);
      await expect(
        service.softDelete(3n, 9n, { userId: 7n }),
      ).rejects.toMatchObject({ response: { code: 'RECORD_NOT_FOUND' } });
      expect(prisma.$transaction).not.toHaveBeenCalled();
    });
  });

  describe('toPublicRecord', () => {
    it('输出字符串 id、ISO 时间、Decimal 转 number、非法 extra 归 null', () => {
      const { service } = makeService();
      const pub = service.toPublicRecord({
        ...makeRecordRow({ occurredAt: NOW, extra: ['x'] }),
        items: [
          makeItemRow({
            metricId: 1n,
            valueNum: { toNumber: () => 4.5 },
            refMin: { toNumber: () => 3 },
            refMax: { toNumber: () => 6 },
            flag: 0,
            confidence: { toNumber: () => 0.95 },
          }),
        ],
      });
      expect(pub).toMatchObject({
        id: '9',
        memberId: '1',
        type: 1,
        occurredAt: NOW.toISOString(),
        source: 2,
        status: 2,
        extra: null,
      });
      expect(pub.items[0]).toEqual({
        id: '11',
        metricId: '1',
        rawName: null,
        name: '血红蛋白',
        category: null,
        valueNum: 4.5,
        valueText: null,
        unit: null,
        refMin: 3,
        refMax: 6,
        refText: null,
        flag: 0,
        confidence: 0.95,
      });
    });
  });
});
