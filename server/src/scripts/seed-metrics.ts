import 'dotenv/config';
import { PrismaMariaDb } from '@prisma/adapter-mariadb';
import { PrismaClient, Prisma } from '../generated/prisma/client.js';
import { loadMetricsSeed, validateMetricsSeed } from './metrics-seed.js';

function toJson(value: unknown): Prisma.InputJsonValue {
  return JSON.parse(JSON.stringify(value)) as Prisma.InputJsonValue;
}

async function main(): Promise<void> {
  const metrics = loadMetricsSeed();
  const errors = validateMetricsSeed(metrics);
  if (errors.length > 0) {
    console.error(`指标词典校验失败（${errors.length} 项）：`);
    for (const error of errors.slice(0, 30)) {
      console.error(`  - ${error}`);
    }
    process.exitCode = 1;
    return;
  }

  const databaseUrl = process.env.DATABASE_URL;
  if (!databaseUrl) {
    console.error('缺少 DATABASE_URL（请在 server/.env 配置）');
    process.exitCode = 1;
    return;
  }
  const url = new URL(databaseUrl);
  const adapter = new PrismaMariaDb({
    host: url.hostname,
    port: Number(url.port || 3306),
    user: decodeURIComponent(url.username),
    password: decodeURIComponent(url.password),
    database: decodeURIComponent(url.pathname.replace(/^\//, '')),
    connectionLimit: 5,
  });
  const prisma = new PrismaClient({ adapter });

  try {
    await prisma.$connect();
    const existingCodes = new Set(
      (
        await prisma.metric.findMany({
          where: { code: { in: metrics.map((m) => m.code) } },
          select: { code: true },
        })
      ).map((row) => row.code),
    );

    for (const m of metrics) {
      const data = {
        name: m.name,
        aliases: toJson(m.aliases),
        category: m.category,
        defaultUnit: m.defaultUnit,
        conversions: toJson(m.conversions),
        isTrendable: m.isTrendable,
        refRules: toJson(m.refRules),
      };
      await prisma.metric.upsert({
        where: { code: m.code },
        create: { code: m.code, ...data },
        update: data,
      });
    }

    const total = await prisma.metric.count();
    const created = metrics.filter((m) => !existingCodes.has(m.code)).length;
    const updated = metrics.length - created;
    console.log(
      `指标词典导入完成：种子 ${metrics.length} 条（新增 ${created}，更新 ${updated}），数据库 metrics 共 ${total} 条`,
    );
    if (total < 150) {
      console.error('数据库 metrics 条数不足 150，未达到步骤 7 完成标准');
      process.exitCode = 1;
    }
  } finally {
    await prisma.$disconnect();
  }
}

await main();
