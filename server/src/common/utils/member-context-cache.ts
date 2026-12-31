import type { RedisService } from '../../modules/redis/redis.service.js';

/** 成员档案摘要缓存（Context Builder）：档案变更时由成员/档案项服务主动失效 */
export const MEMBER_CONTEXT_CACHE_TTL_SECONDS = 600;

export function memberContextCacheKey(memberId: bigint): string {
  return `ai:member-context:${memberId.toString()}`;
}

export async function invalidateMemberContext(
  redis: RedisService | undefined,
  memberId: bigint,
): Promise<void> {
  if (!redis) return;
  try {
    await redis.client.del(memberContextCacheKey(memberId));
  } catch {
    // 缓存失效失败不阻塞业务写操作；摘要有 TTL 兜底
  }
}
