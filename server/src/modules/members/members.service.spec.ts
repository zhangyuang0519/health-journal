import { BadRequestException, HttpException, NotFoundException } from '@nestjs/common';
import type { CryptoService } from '../../common/crypto/crypto.service.js';
import type { PrismaService } from '../prisma/prisma.service.js';
import {
  formatDateOnly,
  parseDateOnly,
  todayInShanghai,
} from './member-date.js';
import { MembersService, MAX_MEMBERS_PER_FAMILY } from './members.service.js';

const NOW = new Date('2026-12-31T00:00:00.000Z');
const CTX = { userId: 9n, ip: '10.0.0.1', ua: 'test-agent' };

function yearsAgo(years: number): string {
  // 取年初避免闰日边界
  const year = Number(todayInShanghai().slice(0, 4));
  return `${year - years}-01-01`;
}

function makeMember(overrides: Record<string, unknown> = {}) {
  return {
    id: 1n,
    familyId: 10n,
    name: '王奶奶',
    gender: 2,
    birthDate: null,
    heightCm: null,
    weightKg: null,
    bloodType: null,
    relation: '奶奶',
    isManaged: false,
    emergencyContactEnc: null,
    extra: null,
    createdAt: NOW,
    updatedAt: NOW,
    deletedAt: null,
    ...overrides,
  };
}

function makePrisma() {
  const prisma = {
    member: {
      findMany: vi.fn(),
      findFirst: vi.fn(),
      findUnique: vi.fn(),
      count: vi.fn(),
      create: vi.fn(),
      update: vi.fn(),
    },
    user: { updateMany: vi.fn() },
    userConsent: { create: vi.fn() },
    auditLog: { create: vi.fn() },
    $transaction: vi.fn(async (fn: (tx: typeof prisma) => unknown) =>
      fn(prisma),
    ),
  };
  return prisma;
}

function makeCrypto() {
  const crypto = {
    encrypt: vi.fn((plain: string) => `enc:${Buffer.from(plain).toString('base64')}`),
    decrypt: vi.fn((payload: string) => {
      if (!payload.startsWith('enc:')) throw new Error('bad ciphertext');
      return Buffer.from(payload.slice(4), 'base64').toString('utf8');
    }),
  };
  return crypto;
}

function makeService() {
  const prisma = makePrisma();
  const crypto = makeCrypto();
  const service = new MembersService(
    prisma as unknown as PrismaService,
    crypto as unknown as CryptoService,
  );
  return { prisma, crypto, service };
}

describe('MembersService', () => {
  it('list 只查当前家庭未删除成员，按 id 升序', async () => {
    const { prisma, service } = makeService();
    prisma.member.findMany.mockResolvedValue([makeMember()]);

    const result = await service.list(10n);

    expect(prisma.member.findMany).toHaveBeenCalledWith({
      where: { familyId: 10n, deletedAt: null },
      orderBy: { id: 'asc' },
    });
    expect(result).toHaveLength(1);
  });

  it('get 未找到/不属于当前家庭时抛 404 MEMBER_NOT_FOUND', async () => {
    const { prisma, service } = makeService();
    prisma.member.findFirst.mockResolvedValue(null);

    await expect(service.get(10n, 1n)).rejects.toThrow(NotFoundException);
    expect(prisma.member.findFirst).toHaveBeenCalledWith({
      where: { id: 1n, familyId: 10n, deletedAt: null },
    });
  });

  it('getForFamily 用于 member_id 校验：不存在 404，其他家庭 403，本家庭返回成员', async () => {
    const { prisma, service } = makeService();
    prisma.member.findFirst.mockResolvedValueOnce(null);
    await expect(service.getForFamily(10n, 1n)).rejects.toThrow(
      NotFoundException,
    );

    prisma.member.findFirst.mockResolvedValueOnce({
      id: 1n,
      familyId: 99n,
    });
    await expect(service.getForFamily(10n, 1n)).rejects.toMatchObject({
      response: { code: 'FAMILY_FORBIDDEN' },
    });

    prisma.member.findFirst.mockResolvedValueOnce({
      id: 1n,
      familyId: 10n,
    });
    prisma.member.findFirst.mockResolvedValueOnce(makeMember());
    const member = await service.getForFamily(10n, 1n);
    expect(member.id).toBe(1n);
  });

  it('create 写入成员并规范化称谓（trim、空串转 null）', async () => {
    const { prisma, service } = makeService();
    prisma.member.count.mockResolvedValue(0);
    prisma.member.create.mockResolvedValue(
      makeMember({ name: '小明', relation: null, gender: 0 }),
    );

    await service.create(10n, { name: '小明', relation: '   ' }, CTX);

    expect(prisma.member.create).toHaveBeenCalledWith({
      data: {
        familyId: 10n,
        name: '小明',
        relation: null,
        gender: 0,
        birthDate: null,
        heightCm: null,
        weightKg: null,
        bloodType: null,
        isManaged: false,
        emergencyContactEnc: null,
      },
    });
  });

  it('create 支持完整档案字段，紧急联系人加密存储', async () => {
    const { prisma, service, crypto } = makeService();
    prisma.member.count.mockResolvedValue(0);
    prisma.member.create.mockResolvedValue(makeMember());

    await service.create(
      10n,
      {
        name: '王奶奶',
        gender: 2,
        birthDate: '1955-03-08',
        heightCm: 160.5,
        weightKg: 55.5,
        bloodType: 1,
        isManaged: true,
        emergencyContact: { name: '张三', phone: '13800138000' },
      },
      CTX,
    );

    const expectedEnc = `enc:${Buffer.from(
      JSON.stringify({ name: '张三', phone: '13800138000' }),
    ).toString('base64')}`;
    expect(crypto.encrypt).toHaveBeenCalledWith(
      JSON.stringify({ name: '张三', phone: '13800138000' }),
    );
    expect(prisma.member.create).toHaveBeenCalledWith({
      data: {
        familyId: 10n,
        name: '王奶奶',
        relation: null,
        gender: 2,
        birthDate: parseDateOnly('1955-03-08'),
        heightCm: 160.5,
        weightKg: 55.5,
        bloodType: 1,
        isManaged: true,
        emergencyContactEnc: expectedEnc,
      },
    });
  });

  it('create 未满 14 周岁儿童未勾选监护人确认抛 400 GUARDIAN_CONFIRM_REQUIRED', async () => {
    const { prisma, service } = makeService();
    prisma.member.count.mockResolvedValue(0);

    let caught: BadRequestException | undefined;
    try {
      await service.create(
        10n,
        { name: '小宝', birthDate: yearsAgo(5) },
        CTX,
      );
    } catch (error) {
      caught = error as BadRequestException;
    }

    expect(caught).toBeInstanceOf(BadRequestException);
    expect(caught?.getResponse()).toMatchObject({
      code: 'GUARDIAN_CONFIRM_REQUIRED',
    });
    expect(prisma.member.create).not.toHaveBeenCalled();
  });

  it('create 儿童勾选监护人确认后创建并写 user_consents(type=3)', async () => {
    const { prisma, service } = makeService();
    prisma.member.count.mockResolvedValue(0);
    prisma.member.create.mockResolvedValue(makeMember({ name: '小宝' }));

    await service.create(
      10n,
      { name: '小宝', birthDate: yearsAgo(5), guardianConfirmed: true },
      CTX,
    );

    expect(prisma.$transaction).toHaveBeenCalled();
    expect(prisma.member.create).toHaveBeenCalled();
    expect(prisma.userConsent.create).toHaveBeenCalledWith({
      data: {
        userId: 9n,
        consentType: 3,
        version: '1.0',
        ip: '10.0.0.1',
      },
    });
  });

  it('create 拒绝无效或未来的出生日期', async () => {
    const { prisma, service } = makeService();
    prisma.member.count.mockResolvedValue(0);

    await expect(
      service.create(10n, { name: '测试', birthDate: '2026-02-30' }, CTX),
    ).rejects.toMatchObject({
      response: { code: 'MEMBER_INVALID_BIRTH_DATE' },
    });

    const [y, m, d] = todayInShanghai().split('-').map(Number);
    const tomorrow = new Date(Date.UTC(y, m - 1, d + 1))
      .toISOString()
      .slice(0, 10);
    await expect(
      service.create(10n, { name: '测试', birthDate: tomorrow }, CTX),
    ).rejects.toMatchObject({
      response: { code: 'MEMBER_INVALID_BIRTH_DATE' },
    });
  });

  it('create 超过每家庭 8 人上限时抛 409 MEMBER_LIMIT_EXCEEDED', async () => {
    const { prisma, service } = makeService();
    prisma.member.count.mockResolvedValue(MAX_MEMBERS_PER_FAMILY);

    let caught: HttpException | undefined;
    try {
      await service.create(10n, { name: '第九位' }, CTX);
    } catch (error) {
      caught = error as HttpException;
    }

    expect(caught).toBeInstanceOf(HttpException);
    expect(caught?.getStatus()).toBe(409);
    expect(caught?.getResponse()).toMatchObject({
      code: 'MEMBER_LIMIT_EXCEEDED',
    });
    expect(prisma.member.create).not.toHaveBeenCalled();
  });

  it('update 只更新传入字段，称谓清空为 null', async () => {
    const { prisma, service } = makeService();
    prisma.member.findFirst.mockResolvedValue(makeMember());
    prisma.member.update.mockResolvedValue(
      makeMember({ name: '王阿姨', relation: null }),
    );

    await service.update(10n, 1n, { name: '王阿姨', relation: '' }, CTX);

    expect(prisma.member.update).toHaveBeenCalledWith({
      where: { id: 1n },
      data: { name: '王阿姨', relation: null },
    });
  });

  it('update 可清空身高/体重/血型/出生日期/紧急联系人', async () => {
    const { prisma, service } = makeService();
    prisma.member.findFirst.mockResolvedValue(
      makeMember({ birthDate: parseDateOnly('1990-01-01') }),
    );
    prisma.member.update.mockResolvedValue(makeMember());

    await service.update(
      10n,
      1n,
      {
        birthDate: null,
        heightCm: null,
        weightKg: null,
        bloodType: null,
        emergencyContact: null,
      },
      CTX,
    );

    expect(prisma.member.update).toHaveBeenCalledWith({
      where: { id: 1n },
      data: {
        birthDate: null,
        heightCm: null,
        weightKg: null,
        bloodType: null,
        emergencyContactEnc: null,
      },
    });
  });

  it('update 把成人改为儿童时需监护人确认，确认后记录 consent', async () => {
    const { prisma, service } = makeService();
    prisma.member.findFirst.mockResolvedValue(
      makeMember({ birthDate: parseDateOnly('1990-01-01') }),
    );
    const childBirth = yearsAgo(5);

    await expect(
      service.update(10n, 1n, { birthDate: childBirth }, CTX),
    ).rejects.toMatchObject({
      response: { code: 'GUARDIAN_CONFIRM_REQUIRED' },
    });
    expect(prisma.member.update).not.toHaveBeenCalled();

    prisma.member.update.mockResolvedValue(
      makeMember({ birthDate: parseDateOnly(childBirth) }),
    );
    await service.update(
      10n,
      1n,
      { birthDate: childBirth, guardianConfirmed: true },
      CTX,
    );

    expect(prisma.member.update).toHaveBeenCalledWith({
      where: { id: 1n },
      data: { birthDate: parseDateOnly(childBirth) },
    });
    expect(prisma.userConsent.create).toHaveBeenCalledWith({
      data: {
        userId: 9n,
        consentType: 3,
        version: '1.0',
        ip: '10.0.0.1',
      },
    });
  });

  it('update 编辑已有儿童且出生日期未变时无需再次确认', async () => {
    const { prisma, service } = makeService();
    const childBirth = yearsAgo(5);
    prisma.member.findFirst.mockResolvedValue(
      makeMember({ birthDate: parseDateOnly(childBirth) }),
    );
    prisma.member.update.mockResolvedValue(makeMember({ name: '小宝' }));

    await service.update(
      10n,
      1n,
      { name: '小宝', birthDate: childBirth },
      CTX,
    );

    expect(prisma.$transaction).not.toHaveBeenCalled();
    expect(prisma.userConsent.create).not.toHaveBeenCalled();
    expect(prisma.member.update).toHaveBeenCalledWith({
      where: { id: 1n },
      data: { name: '小宝', birthDate: parseDateOnly(childBirth) },
    });
  });

  it('update 空对象直接返回原成员，不写库', async () => {
    const { prisma, service } = makeService();
    const existing = makeMember();
    prisma.member.findFirst.mockResolvedValue(existing);

    const result = await service.update(10n, 1n, {}, CTX);

    expect(result).toBe(existing);
    expect(prisma.member.update).not.toHaveBeenCalled();
  });

  it('softDelete 软删成员、清空所有账号当前成员并写审计日志', async () => {
    const { prisma, service } = makeService();
    prisma.member.findFirst.mockResolvedValue(makeMember());

    await service.softDelete(10n, 1n, CTX);

    expect(prisma.member.update).toHaveBeenCalledWith({
      where: { id: 1n },
      data: { deletedAt: expect.any(Date) as Date },
    });
    expect(prisma.user.updateMany).toHaveBeenCalledWith({
      where: { currentMemberId: 1n },
      data: { currentMemberId: null },
    });
    expect(prisma.auditLog.create).toHaveBeenCalledWith({
      data: {
        userId: 9n,
        action: 'member.delete',
        targetType: 'member',
        targetId: 1n,
        ip: '10.0.0.1',
        ua: 'test-agent',
      },
    });
  });

  it('softDelete 找不到成员时抛 404 且不写库', async () => {
    const { prisma, service } = makeService();
    prisma.member.findFirst.mockResolvedValue(null);

    await expect(service.softDelete(10n, 1n, { userId: 9n })).rejects.toThrow(
      NotFoundException,
    );
    expect(prisma.$transaction).not.toHaveBeenCalled();
  });

  it('toPublic 输出完整字段、解密紧急联系人并计算是否儿童', () => {
    const { service } = makeService();
    const childBirth = yearsAgo(5);
    const enc = `enc:${Buffer.from(
      JSON.stringify({ name: '张三', phone: '13800138000' }),
    ).toString('base64')}`;
    const pub = service.toPublic(
      makeMember({
        birthDate: parseDateOnly(childBirth),
        heightCm: 130.5,
        weightKg: 28.2,
        bloodType: 2,
        isManaged: true,
        emergencyContactEnc: enc,
      }),
    );

    expect(pub).toEqual({
      id: '1',
      name: '王奶奶',
      gender: 2,
      birthDate: childBirth,
      heightCm: 130.5,
      weightKg: 28.2,
      bloodType: 2,
      relation: '奶奶',
      isManaged: true,
      isChild: true,
      emergencyContact: { name: '张三', phone: '13800138000' },
      createdAt: NOW.toISOString(),
      updatedAt: NOW.toISOString(),
    });
  });

  it('toPublic 对损坏的紧急联系人密文返回 null，成人 isChild=false', () => {
    const { service } = makeService();
    const pub = service.toPublic(
      makeMember({
        birthDate: parseDateOnly('1990-01-01'),
        emergencyContactEnc: 'not-valid-ciphertext',
      }),
    );
    expect(pub.emergencyContact).toBeNull();
    expect(pub.isChild).toBe(false);
    expect(pub.birthDate).toBe('1990-01-01');
    expect(formatDateOnly(parseDateOnly('1990-01-01'))).toBe('1990-01-01');
  });
});
