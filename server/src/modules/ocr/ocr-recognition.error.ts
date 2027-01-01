/** 识别失败且可向用户展示原因的错误（如文件格式不支持、模型未配置等） */
export class OcrRecognitionError extends Error {
  constructor(readonly userMessage: string) {
    super(userMessage);
    this.name = 'OcrRecognitionError';
  }
}
