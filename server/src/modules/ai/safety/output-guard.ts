import { Injectable } from '@nestjs/common';

const BANNED_WORD_RULES: Array<{ pattern: RegExp; replacement: string }> = [
  { pattern: /问诊/g, replacement: '咨询' },
  { pattern: /诊断/g, replacement: '健康判断' },
  { pattern: /治疗/g, replacement: '处理' },
  { pattern: /治愈/g, replacement: '好转' },
  { pattern: /筛查/g, replacement: '检查' },
  { pattern: /评估患病风险/g, replacement: '健康参考' },
];

/**
 * 药物剂量表述（数字 + 剂量单位）。
 * 排除检验单位（mg/dL、g/L、ml/L 等），避免误伤血糖、血红蛋白、白蛋白等指标解读。
 */
const DOSE_UNIT_PATTERN =
  /\d+(?:\.\d+)?\s*(?:(?:mg|毫克|μg|ug|微克|IU|单位|片|粒|袋|颗|支|滴)|(?:ml|毫升|g|克))(?!\s*\/\s*(?:[dcmμu]?[lLgG]|升|分升|毫升))/gi;

const MEDICATION_CONTEXT =
  /(药|胶囊|片剂|口服|服用|服药|吃药|用药|剂量|疗程|每次吃|每次服|按次服|布洛芬|对乙酰氨基酚|阿莫西林|头孢|阿司匹林|胰岛素|降压药|降糖药|抗生素|止痛药|退烧药|中成药)/;

const FREQUENCY_PATTERN =
  /(?:每日|每天|一日|一天|每晚|每早|每晨|每次)\s*(?:服用|服药|吃|服)?\s*(?:[一二两三四五六七八九十半]+|\d+)\s*次/g;

const COURSE_PATTERN =
  /(?:连用|连续服用|连续使用|疗程)\s*(?:[一二两三四五六七八九十]+|\d+)\s*(?:天|日|周|个月)/g;

/** 用药时长上限表述（如“退烧用药不超过 3 天”“止痛最多吃 5 天”）也属于疗程 */
const DURATION_PATTERN =
  /(?:用药|服用|服药|吃药|吃|使用|连用|退烧|止痛|解热)[^。；\n]{0,10}?(?:不超过|不宜超过|不要超过|别超过|最多)\s*(?:[一二两三四五六七八九十]+|\d+)\s*(?:天|日|周)/g;

/** 药品规格/浓度数字（如 20mg/ml、0.3g/片）：DOSE_UNIT_PATTERN 为避免误伤检验单位会放行，药物语境下单独过滤 */
const CONCENTRATION_PATTERN =
  /\d+(?:\.\d+)?\s*(?:mg|毫克|g|克|ml|毫升)\s*\/\s*(?:ml|毫升|片|粒|袋|支)/gi;

const REPLACEMENT = '请遵医嘱';
const REPEATED_REPLACEMENT = /(?:请遵医嘱[，,、；;/\s]*){2,}/g;

export interface OutputFilterStream {
  /** 输入模型增量，返回可安全下发给客户端的已过滤文本（可能为空） */
  push(chunk: string): string;
  /** 流结束时冲刷缓冲区 */
  flush(): string;
}

/**
 * 按句缓冲的流式输出过滤器：完整句子经过滤后再下发，
 * 避免禁用词/剂量表述被模型分块切碎后穿透过滤。
 */
export class SentenceBufferedOutputFilter implements OutputFilterStream {
  private buffer = '';

  constructor(private readonly filterText: (text: string) => string) {}

  push(chunk: string): string {
    this.buffer += chunk;
    let lastBoundary = -1;
    for (let i = this.buffer.length - 1; i >= 0; i -= 1) {
      const char = this.buffer[i];
      if (
        char === '。' ||
        char === '！' ||
        char === '？' ||
        char === '!' ||
        char === '?' ||
        char === '；' ||
        char === ';' ||
        char === '\n'
      ) {
        lastBoundary = i;
        break;
      }
    }
    if (lastBoundary < 0) return '';
    const ready = this.buffer.slice(0, lastBoundary + 1);
    this.buffer = this.buffer.slice(lastBoundary + 1);
    return this.filterText(ready);
  }

  flush(): string {
    if (this.buffer.length === 0) return '';
    const ready = this.filterText(this.buffer);
    this.buffer = '';
    return ready;
  }
}

/**
 * 输出过滤（流水线第 7 步）：
 * - AGENTS.md §5 禁用词替换为合规表述；
 * - 具体药物剂量/频次/疗程替换为“请遵医嘱”，保留其余健康建议；
 * - 不误伤 mmHg、mmol/L、g/L、mg/dL、℃、次/分 等检查单位。
 * 每条回答的固定免责声明与“AI 生成，仅供参考”标识由客户端固定展示。
 */
@Injectable()
export class OutputGuard {
  filter(text: string): string {
    if (text.length === 0) return text;

    let output = text;
    for (const rule of BANNED_WORD_RULES) {
      output = output.replace(rule.pattern, rule.replacement);
    }
    output = output.replace(DOSE_UNIT_PATTERN, REPLACEMENT);
    if (MEDICATION_CONTEXT.test(output)) {
      output = output
        .replace(FREQUENCY_PATTERN, REPLACEMENT)
        .replace(COURSE_PATTERN, REPLACEMENT)
        .replace(DURATION_PATTERN, REPLACEMENT)
        .replace(CONCENTRATION_PATTERN, REPLACEMENT);
    }
    return output.replace(REPEATED_REPLACEMENT, REPLACEMENT);
  }

  createStreamFilter(): OutputFilterStream {
    return new SentenceBufferedOutputFilter((text) => this.filter(text));
  }
}
