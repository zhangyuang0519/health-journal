import { Injectable } from '@nestjs/common';

/**
 * 输入红旗症状检测（流水线第 3 步）。
 * 步骤 11 最小版返回 false；步骤 12 接入可配置词表/规则表并由人审核词表。
 */
@Injectable()
export class RedFlagDetector {
  detect(_text: string): boolean {
    return false;
  }
}
