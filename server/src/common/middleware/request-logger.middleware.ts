import { Logger } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import type { NextFunction, Request, Response } from 'express';

const logger = new Logger('HTTP');

/**
 * 请求日志：只记录方法、路径、状态码、耗时、requestId。
 * 不记录请求体 / 响应体（可能含手机号、验证码、健康数据）。
 */
export function requestLogger(
  req: Request,
  res: Response,
  next: NextFunction,
): void {
  const start = Date.now();
  const requestId = randomUUID();
  res.setHeader('x-request-id', requestId);

  res.on('finish', () => {
    logger.log(
      `${req.method} ${req.path} ${res.statusCode} ${Date.now() - start}ms requestId=${requestId}`,
    );
  });

  next();
}
