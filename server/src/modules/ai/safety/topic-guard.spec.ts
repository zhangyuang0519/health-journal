import type { PrismaService } from '../../prisma/prisma.service.js';
import type { RedisService } from '../../redis/redis.service.js';
import {
  TopicGuard,
  offTopicCounterKey,
  secondsUntilNextShanghaiMidnight,
  shanghaiDay,
} from './topic-guard.js';

interface RedisHarness {
  redis: RedisService;
  multiCalls: number;
  keys: string[];
  ttls: number[];
}

function makeRedis(options: { fail?: boolean } = {}): RedisHarness {
  const state = { multiCalls: 0, keys: [] as string[], ttls: [] as number[] };
  let count = 0;
  const store = new Map<string, number>();
  const client = {
    multi: () => {
      state.multiCalls += 1;
      let currentKey = '';
      const chain = {
        incr(key: string) {
          currentKey = key;
          state.keys.push(key);
          return chain;
        },
        expire(_key: string, ttl: number) {
          state.ttls.push(ttl);
          return chain;
        },
        async exec() {
          if (options.fail) throw new Error('redis down');
          count = (store.get(currentKey) ?? 0) + 1;
          store.set(currentKey, count);
          return [
            [null, count],
            [null, 1],
          ];
        },
      };
      return chain;
    },
  };
  return {
    redis: { client } as unknown as RedisService,
    get multiCalls() {
      return state.multiCalls;
    },
    get keys() {
      return state.keys;
    },
    get ttls() {
      return state.ttls;
    },
  };
}

function makePrisma(name: string | null = '王奶奶') {
  const findUnique = vi.fn(async () => (name === null ? null : { name }));
  return {
    prisma: { member: { findUnique } } as unknown as PrismaService,
    findUnique,
  };
}

const OFF_TOPIC = {
  userId: 9n,
  memberId: 5n,
  conversationId: 10n,
  content: '帮我写首诗',
  intent: 'off_topic' as const,
};

describe('TopicGuard', () => {
  it('非偏题不计数、不查成员，直接放行', async () => {
    const redis = makeRedis();
    const { prisma, findUnique } = makePrisma();
    const guard = new TopicGuard(redis.redis, prisma);

    const result = await guard.check({ ...OFF_TOPIC, intent: 'health' });

    expect(result).toEqual({ blocked: false });
    expect(redis.multiCalls).toBe(0);
    expect(findUnique).not.toHaveBeenCalled();
  });

  it('当日第 1/2/3 次递进话术（第 3 次起带快捷卡片），第 4 次起固定话术，均不调用对话模型', async () => {
    const redis = makeRedis();
    const { prisma } = makePrisma('王奶奶');
    const guard = new TopicGuard(redis.redis, prisma);

    const first = await guard.check(OFF_TOPIC);
    expect(first.blocked).toBe(true);
    expect(first.count).toBe(1);
    expect(first.reply).toContain('超出了我的能力范围');
    expect(first.quickReplies).toBeUndefined();

    const second = await guard.check(OFF_TOPIC);
    expect(second.count).toBe(2);
    expect(second.reply).toContain('王奶奶');
    expect(second.reply).toContain('血压');
    expect(second.quickReplies).toBeUndefined();

    const third = await guard.check(OFF_TOPIC);
    expect(third.count).toBe(3);
    expect(third.reply).toContain('第三次提醒');
    expect(third.reply).toContain('您可以试试');
    expect(third.quickReplies).toHaveLength(3);

    const fourth = await guard.check(OFF_TOPIC);
    expect(fourth.count).toBe(4);
    expect(fourth.reply).toContain('本条为系统自动回复');
    expect(fourth.quickReplies).toHaveLength(3);

    const fifth = await guard.check(OFF_TOPIC);
    expect(fifth.count).toBe(5);
    expect(fifth.reply).toBe(fourth.reply);
    expect(fifth.quickReplies).toHaveLength(3);
  });

  it('切换成员/新建会话（conversationId 变化）重新从第 1 次计数，不带着旧会话次数弹卡片', async () => {
    const redis = makeRedis();
    const { prisma } = makePrisma('王奶奶');
    const guard = new TopicGuard(redis.redis, prisma);

    for (let i = 0; i < 4; i += 1) await guard.check(OFF_TOPIC);

    const otherConversation = await guard.check({
      ...OFF_TOPIC,
      conversationId: 11n,
    });
    expect(otherConversation.count).toBe(1);
    expect(otherConversation.reply).toContain('超出了我的能力范围');
    expect(otherConversation.quickReplies).toBeUndefined();
  });

  it('计数 key 为 offtopic:{userId}:{conversationId}:{北京时间日期}，TTL 到次日零点', async () => {
    vi.useFakeTimers();
    try {
      vi.setSystemTime(new Date('2026-12-31T15:59:00.000Z')); // 北京时间 23:59
      expect(shanghaiDay()).toBe('2026-12-31');
      expect(secondsUntilNextShanghaiMidnight()).toBe(60);
      expect(offTopicCounterKey(9n, 10n)).toBe('offtopic:9:10:2026-12-31');

      const redis = makeRedis();
      const { prisma } = makePrisma();
      const guard = new TopicGuard(redis.redis, prisma);
      await guard.check(OFF_TOPIC);
      expect(redis.keys).toEqual(['offtopic:9:10:2026-12-31']);
      expect(redis.ttls).toEqual([60]);

      vi.setSystemTime(new Date('2026-12-31T16:01:00.000Z')); // 北京时间次日 00:01
      expect(shanghaiDay()).toBe('2027-01-01');
      expect(offTopicCounterKey(9n, 10n)).toBe('offtopic:9:10:2027-01-01');
    } finally {
      vi.useRealTimers();
    }
  });

  it('Redis 异常时 fail-closed：仍拦截偏题并返回固定话术', async () => {
    const redis = makeRedis({ fail: true });
    const { prisma } = makePrisma();
    const guard = new TopicGuard(redis.redis, prisma);

    const result = await guard.check(OFF_TOPIC);

    expect(result.blocked).toBe(true);
    expect(result.count).toBe(0);
    expect(result.reply).toContain('本条为系统自动回复');
    expect(result.quickReplies).toHaveLength(3);
  });

  it('成员名缺失时话术用“家人”兜底', async () => {
    const redis = makeRedis();
    const { prisma } = makePrisma(null);
    const guard = new TopicGuard(redis.redis, prisma);
    await guard.check(OFF_TOPIC);
    const second = await guard.check(OFF_TOPIC);
    expect(second.reply).toContain('家人');
  });
});
