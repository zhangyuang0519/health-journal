import { Injectable } from '@nestjs/common';

/**
 * 输出过滤（流水线第 7 步）。
 * 步骤 11 最小版先透传；步骤 12 接入药剂量正则拦截、敏感词过滤与固定免责声明处理。
 */
@Injectable()
export class OutputGuard {
  filter(text: string): string {
    return text;
  }
}
