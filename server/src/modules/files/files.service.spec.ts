import type { PrismaService } from '../prisma/prisma.service.js';
import type { StorageService } from '../storage/storage.service.js';
import { FilesService, MAX_UPLOAD_BYTES } from './files.service.js';

const NOW = new Date('2026-06-01T00:00:00.000Z');

function makeFileRow(overrides: Record<string, unknown> = {}) {
  return {
    id: 31n,
    recordId: null,
    uploaderUserId: 7n,
    ossKey: 'uploads/3/1/0f7e0c1a-1111-4222-8333-444455556666.pdf',
    mime: 'application/pdf',
    sizeBytes: 1234,
    sha256: 'abc123',
    createdAt: NOW,
    ...overrides,
  };
}

function makeService() {
  const prisma = {
    file: {
      findFirst: vi.fn(),
      create: vi.fn(),
    },
  };
  const storage = {
    createUploadUrl: vi.fn(),
    statObject: vi.fn(),
    getObjectSha256: vi.fn(),
  };
  const service = new FilesService(
    prisma as unknown as PrismaService,
    storage as unknown as StorageService,
  );
  return { prisma, storage, service };
}

const KEY_PDF = 'uploads/3/1/0f7e0c1a-1111-4222-8333-444455556666.pdf';

describe('FilesService', () => {
  it('upload-ticket 生成成员目录下的对象键并签发 15 分钟直传 URL', async () => {
    const { storage, service } = makeService();
    storage.createUploadUrl.mockResolvedValue('http://minio/put?sig=1');

    const ticket = await service.createUploadTicket(3n, 1n, {
      member_id: '1',
      file_name: '体检报告.pdf',
      mime: 'application/pdf',
      size_bytes: 1024,
    });

    expect(ticket.ossKey).toMatch(
      /^uploads\/3\/1\/[0-9a-f-]{36}\.pdf$/,
    );
    expect(ticket).toMatchObject({
      uploadUrl: 'http://minio/put?sig=1',
      method: 'PUT',
      mime: 'application/pdf',
      expiresInSeconds: 900,
      maxSizeBytes: MAX_UPLOAD_BYTES,
    });
    expect(storage.createUploadUrl).toHaveBeenCalledWith(
      ticket.ossKey,
      900,
    );
  });

  it('按扩展名推断 MIME（docx/png），不支持的格式抛 400', async () => {
    const { service } = makeService();
    const docx = await service.createUploadTicket(3n, 1n, {
      member_id: '1',
      file_name: '就诊记录.DOCX',
    });
    expect(docx.mime).toBe(
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    );
    expect(docx.ossKey.endsWith('.docx')).toBe(true);

    const png = await service.createUploadTicket(3n, 1n, {
      member_id: '1',
      file_name: 'photo.png',
      mime: 'image/png',
    });
    expect(png.mime).toBe('image/png');
    expect(png.ossKey.endsWith('.png')).toBe(true);

    await expect(
      service.createUploadTicket(3n, 1n, {
        member_id: '1',
        file_name: 'virus.exe',
      }),
    ).rejects.toMatchObject({ response: { code: 'FILE_TYPE_NOT_ALLOWED' } });
    await expect(
      service.createUploadTicket(3n, 1n, {
        member_id: '1',
        file_name: 'notes.txt',
      }),
    ).rejects.toMatchObject({ response: { code: 'FILE_TYPE_NOT_ALLOWED' } });
  });

  it('超过 10MB 抛 FILE_TOO_LARGE；存储不可用抛 503', async () => {
    const { storage, service } = makeService();
    await expect(
      service.createUploadTicket(3n, 1n, {
        member_id: '1',
        file_name: 'big.pdf',
        size_bytes: MAX_UPLOAD_BYTES + 1,
      }),
    ).rejects.toMatchObject({ response: { code: 'FILE_TOO_LARGE' } });

    storage.createUploadUrl.mockRejectedValue(new Error('down'));
    await expect(
      service.createUploadTicket(3n, 1n, {
        member_id: '1',
        file_name: 'report.pdf',
      }),
    ).rejects.toMatchObject({ response: { code: 'STORAGE_UNAVAILABLE' } });
  });

  it('complete 校验对象存在/大小并登记 SHA-256 与文件元数据', async () => {
    const { prisma, storage, service } = makeService();
    prisma.file.findFirst.mockResolvedValue(null);
    storage.statObject.mockResolvedValue({ size: 1234 });
    storage.getObjectSha256.mockResolvedValue('abc123');
    prisma.file.create.mockResolvedValue(makeFileRow());

    const file = await service.completeUpload(3n, 1n, 7n, {
      member_id: '1',
      oss_key: KEY_PDF,
    });

    expect(prisma.file.create).toHaveBeenCalledWith({
      data: {
        uploaderUserId: 7n,
        ossKey: KEY_PDF,
        mime: 'application/pdf',
        sizeBytes: 1234,
        sha256: 'abc123',
      },
    });
    expect(file).toMatchObject({
      id: '31',
      ossKey: KEY_PDF,
      mime: 'application/pdf',
      sizeBytes: 1234,
      sha256: 'abc123',
    });
  });

  it('complete 幂等：已登记过的对象直接返回，不重复写库', async () => {
    const { prisma, storage, service } = makeService();
    prisma.file.findFirst.mockResolvedValue(makeFileRow());

    const file = await service.completeUpload(3n, 1n, 7n, {
      member_id: '1',
      oss_key: KEY_PDF,
    });

    expect(file.id).toBe('31');
    expect(storage.statObject).not.toHaveBeenCalled();
    expect(prisma.file.create).not.toHaveBeenCalled();
  });

  it('complete 拒绝跨成员/跨家庭的 ossKey、未上传、空文件与超限文件', async () => {
    const { prisma, storage, service } = makeService();
    const base = { member_id: '1' };

    await expect(
      service.completeUpload(3n, 1n, 7n, {
        ...base,
        oss_key: 'uploads/3/2/0f7e0c1a-1111-4222-8333-444455556666.pdf',
      }),
    ).rejects.toMatchObject({ response: { code: 'FILE_INVALID_KEY' } });
    await expect(
      service.completeUpload(3n, 1n, 7n, {
        ...base,
        oss_key: '/etc/passwd',
      }),
    ).rejects.toMatchObject({ response: { code: 'FILE_INVALID_KEY' } });

    prisma.file.findFirst.mockResolvedValue(null);
    storage.statObject.mockResolvedValue(null);
    await expect(
      service.completeUpload(3n, 1n, 7n, { ...base, oss_key: KEY_PDF }),
    ).rejects.toMatchObject({ response: { code: 'FILE_NOT_UPLOADED' } });

    storage.statObject.mockResolvedValue({ size: 0 });
    await expect(
      service.completeUpload(3n, 1n, 7n, { ...base, oss_key: KEY_PDF }),
    ).rejects.toMatchObject({ response: { code: 'FILE_EMPTY' } });

    storage.statObject.mockResolvedValue({ size: MAX_UPLOAD_BYTES + 1 });
    await expect(
      service.completeUpload(3n, 1n, 7n, { ...base, oss_key: KEY_PDF }),
    ).rejects.toMatchObject({ response: { code: 'FILE_TOO_LARGE' } });

    storage.statObject.mockRejectedValue(new Error('down'));
    await expect(
      service.completeUpload(3n, 1n, 7n, { ...base, oss_key: KEY_PDF }),
    ).rejects.toMatchObject({ response: { code: 'STORAGE_UNAVAILABLE' } });
    expect(prisma.file.create).not.toHaveBeenCalled();
  });
});
