import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export type RedFlagType = 'emergency' | 'mental_health';

export interface RedFlagRule {
  id: string;
  type: RedFlagType;
  group: 'adult' | 'child' | 'mental';
  label: string;
  patterns: string[];
}

export interface RedFlagRulesConfig {
  version: number;
  rules: RedFlagRule[];
}

export interface TopicRepliesConfig {
  replies: string[];
  fixedReply: string;
  quickReplies: string[];
}

const CONFIG_DIR = 'config/safety';

/**
 * 安全配置文件位于 server/config/safety/（与代码解耦，便于运营期增删词表与话术）。
 * 优先按当前工作目录定位（服务固定从 server/ 目录启动），找不到时再按模块相对路径兜底。
 */
function configPath(fileName: string): string {
  const fromCwd = path.resolve(process.cwd(), CONFIG_DIR, fileName);
  if (fs.existsSync(fromCwd)) return fromCwd;
  const here = path.dirname(fileURLToPath(import.meta.url));
  // src/modules/ai/safety 与 dist/modules/ai/safety 向上 4 层都是 server/
  return path.resolve(here, '../../../..', CONFIG_DIR, fileName);
}

function readJsonFile<T>(fileName: string): T {
  const fullPath = configPath(fileName);
  return JSON.parse(fs.readFileSync(fullPath, 'utf8')) as T;
}

let topicRepliesCache: TopicRepliesConfig | null = null;
let redFlagRulesCache: RedFlagRulesConfig | null = null;

export function loadTopicRepliesConfig(): TopicRepliesConfig {
  if (topicRepliesCache) return topicRepliesCache;
  const config = readJsonFile<TopicRepliesConfig>('topic-replies.json');
  if (
    !Array.isArray(config.replies) ||
    config.replies.length !== 3 ||
    typeof config.fixedReply !== 'string' ||
    config.fixedReply.trim().length === 0 ||
    !Array.isArray(config.quickReplies) ||
    config.quickReplies.length === 0
  ) {
    throw new Error('topic-replies.json 配置不完整');
  }
  topicRepliesCache = config;
  return config;
}

export function loadRedFlagRules(): RedFlagRulesConfig {
  if (redFlagRulesCache) return redFlagRulesCache;
  const config = readJsonFile<RedFlagRulesConfig>('red-flags.json');
  if (!Array.isArray(config.rules) || config.rules.length === 0) {
    throw new Error('red-flags.json 配置为空');
  }
  const seenIds = new Set<string>();
  for (const rule of config.rules) {
    if (!rule.id || seenIds.has(rule.id)) {
      throw new Error(`red-flags.json 规则 id 缺失或重复: ${String(rule.id)}`);
    }
    seenIds.add(rule.id);
    if (rule.type !== 'emergency' && rule.type !== 'mental_health') {
      throw new Error(`red-flags.json 规则类型错误: ${rule.id}`);
    }
    if (!Array.isArray(rule.patterns) || rule.patterns.length === 0) {
      throw new Error(`red-flags.json 规则缺少关键词: ${rule.id}`);
    }
    for (const pattern of rule.patterns) {
      try {
        new RegExp(pattern, 'i');
      } catch {
        throw new Error(`red-flags.json 规则正则非法: ${rule.id}`);
      }
    }
  }
  redFlagRulesCache = config;
  return config;
}
