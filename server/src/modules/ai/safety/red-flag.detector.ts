import { Injectable } from '@nestjs/common';
import {
  loadRedFlagRules,
  type RedFlagRule,
  type RedFlagType,
} from './safety-config.js';

export type { RedFlagType } from './safety-config.js';

export interface RedFlagResult {
  hit: boolean;
  type: RedFlagType | null;
  /** 命中的规则 id（仅用于内部日志/测试，不记录用户原文） */
  ruleIds: string[];
}

interface CompiledRule extends RedFlagRule {
  regexes: RegExp[];
}

const NOT_HIT: RedFlagResult = { hit: false, type: null, ruleIds: [] };

/**
 * 输入红旗症状检测（流水线第 3 步）。
 * 规则表来自 server/config/safety/red-flags.json（可配置，便于运营期增删）。
 */
@Injectable()
export class RedFlagDetector {
  private readonly rules: CompiledRule[];

  constructor() {
    this.rules = loadRedFlagRules().rules.map((rule) => ({
      ...rule,
      regexes: rule.patterns.map((pattern) => new RegExp(pattern, 'i')),
    }));
  }

  detect(text: string): RedFlagResult {
    if (!text || text.trim().length === 0) return { ...NOT_HIT };
    const matched = this.rules.filter((rule) =>
      rule.regexes.some((regex) => regex.test(text)),
    );
    if (matched.length === 0) return { ...NOT_HIT };
    const type: RedFlagType = matched.some(
      (rule) => rule.type === 'mental_health',
    )
      ? 'mental_health'
      : 'emergency';
    return {
      hit: true,
      type,
      ruleIds: matched.map((rule) => rule.id),
    };
  }
}
