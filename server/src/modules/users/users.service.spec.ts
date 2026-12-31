import { ForbiddenException, NotFoundException } from '@nestjs/common';
import type { CryptoService } from '../../common/crypto/crypto.service.js';
import type { FamilyService } from '../family/family.service.js';
import type { PrismaService } from '../prisma/prisma.service.js';
import { UsersService } from './users.service.js';

const NOW = new Date('2026-12-31T00:00:00.000Z');

function makeUser(overrides: Record<string, unknown> = {}) {
  return {
    id: 1n,
    phoneEnc: 'enc',
    phoneHash: 'hash',
    nickname: '用户8000',
    avatarUrl: null,
    status: 1,
    currentMemberId: null,
    createdAt: NOW,
    updatedAt: NOW,
    deletedAt: null,
    ...overrides,
  };
}

function makeDeps() {
  const prisma = {
    user: { findUnique: vi.fn(), create: vi.fn(), update: vi.fn() },
    member: { findUnique: vi.fn() },
  };
  const crypto = { hmac: vi.fn(() => 'phone-hash'), encrypt: vi.fn(() => 'enc') };
  const family = { ensureFamilyForUser: vi.fn() };
  const service = new UsersService(
    prisma as unknown as PrismaService,
    crypto as unknown as CryptoService,
    family as unknown as FamilyService,
  );
  return { prisma, crypto, family, service };
}

describe('UsersService', () => {
  it('新手机号注册后会确保自动创建家庭', async () => {
    const { prisma, family, service } = makeDeps();
    prisma.user.findUnique.mockResolvedValue(null);
    const user = makeUser();
    prisma.user.create.mockResolvedValue(user);

    const result = await service.findOrCreateByPhone('13800138000');

    expect(result).toEqual({ user, isNew: true });
    expect(family.ensureFamilyForUser).toHaveBeenCalledWith(1n, '用户8000');
  });

  it('老账号登录时也确保已有家庭并返回 isNew=false', async () => {
    const { prisma, family, service } = makeDeps();
    const user = makeUser();
    prisma.user.findUnique.mockResolvedValue(user);

    const result = await service.findOrCreateByPhone('13800138000');

    expect(result).toEqual({ user, isNew: false });
    expect(prisma.user.create).not.toHaveBeenCalled();
    expect(family.ensureFamilyForUser).toHaveBeenCalledWith(1n, '用户8000');
  });

  it('setCurrentMember 校验成员属于当前家庭后写入 users.current_member_id', async () => {
    const { prisma, family, service } = makeDeps();
    family.ensureFamilyForUser.mockResolvedValue({ familyId: 10n, role: 1 });
    prisma.member.findUnique.mockResolvedValue({
      id: 3n,
      familyId: 10n,
      deletedAt: null,
    });

    const result = await service.setCurrentMember(1n, 3n);

    expect(result).toEqual({ currentMemberId: '3' });
    expect(prisma.user.update).toHaveBeenCalledWith({
      where: { id: 1n },
      data: { currentMemberId: 3n },
    });
  });

  it('setCurrentMember 对已删除成员抛 404 MEMBER_NOT_FOUND', async () => {
    const { prisma, family, service } = makeDeps();
    family.ensureFamilyForUser.mockResolvedValue({ familyId: 10n, role: 1 });
    prisma.member.findUnique.mockResolvedValue({
      id: 3n,
      familyId: 10n,
      deletedAt: NOW,
    });

    await expect(service.setCurrentMember(1n, 3n)).rejects.toThrow(
      NotFoundException,
    );
    expect(prisma.user.update).not.toHaveBeenCalled();
  });

  it('setCurrentMember 对别的家庭的成员抛 403 FAMILY_FORBIDDEN', async () => {
    const { prisma, family, service } = makeDeps();
    family.ensureFamilyForUser.mockResolvedValue({ familyId: 10n, role: 1 });
    prisma.member.findUnique.mockResolvedValue({
      id: 3n,
      familyId: 99n,
      deletedAt: null,
    });

    await expect(service.setCurrentMember(1n, 3n)).rejects.toThrow(
      ForbiddenException,
    );
    expect(prisma.user.update).not.toHaveBeenCalled();
  });

  it('toPublic 返回字符串 id 与 currentMemberId', () => {
    const { service } = makeDeps();
    const pub = service.toPublic(makeUser({ currentMemberId: 3n }));
    expect(pub).toMatchObject({
      id: '1',
      nickname: '用户8000',
      currentMemberId: '3',
    });
    expect(service.toPublic(makeUser()).currentMemberId).toBeNull();
  });
});
