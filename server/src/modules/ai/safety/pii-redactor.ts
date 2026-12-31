import { Injectable } from '@nestjs/common';

/**
 * PII 脱敏（流水线第 4 步）：用户输入进入模型前，替换身份证号与手机号。
 * 步骤 12 再补充详细地址等规则；数据库仍保存用户原消息，只对发往模型的内容脱敏。
 */
@Injectable()
export class PiiRedactor {
  private static readonly ID_CARD_PATTERN =
    /(?<!\d)\d{17}[\dXx](?!\d)/g;
  private static readonly PHONE_PATTERN = /(?<!\d)1[3-9]\d{9}(?!\d)/g;

  redact(text: string): string {
    return text
      .replace(PiiRedactor.ID_CARD_PATTERN, '[身份证号已隐藏]')
      .replace(PiiRedactor.PHONE_PATTERN, '[手机号已隐藏]');
  }
}
