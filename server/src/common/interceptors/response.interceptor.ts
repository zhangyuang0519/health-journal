import {
  CallHandler,
  ExecutionContext,
  Injectable,
  NestInterceptor,
} from '@nestjs/common';
import { map, Observable } from 'rxjs';

/** 成功响应统一包一层：{ code: 'OK', data } */
@Injectable()
export class ResponseInterceptor<T>
  implements NestInterceptor<T, { code: 'OK'; data: T | null }>
{
  intercept(
    _context: ExecutionContext,
    next: CallHandler<T>,
  ): Observable<{ code: 'OK'; data: T | null }> {
    return next.handle().pipe(
      map((data) => ({
        code: 'OK' as const,
        data: (data ?? null) as T | null,
      })),
    );
  }
}
