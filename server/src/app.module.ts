import { Module } from '@nestjs/common';
import { ConfigModule } from '@nestjs/config';
import { APP_FILTER, APP_INTERCEPTOR } from '@nestjs/core';
import { CryptoModule } from './common/crypto/crypto.module.js';
import { AllExceptionsFilter } from './common/filters/all-exceptions.filter.js';
import { ResponseInterceptor } from './common/interceptors/response.interceptor.js';
import { AuthModule } from './modules/auth/auth.module.js';
import { ConversationsModule } from './modules/conversations/conversations.module.js';
import { FamilyModule } from './modules/family/family.module.js';
import { FilesModule } from './modules/files/files.module.js';
import { HealthModule } from './modules/health/health.module.js';
import { MembersModule } from './modules/members/members.module.js';
import { MetricsModule } from './modules/metrics/metrics.module.js';
import { OcrModule } from './modules/ocr/ocr.module.js';
import { PrismaModule } from './modules/prisma/prisma.module.js';
import { RecordsModule } from './modules/records/records.module.js';
import { RedisModule } from './modules/redis/redis.module.js';
import { StorageModule } from './modules/storage/storage.module.js';
import { UsersModule } from './modules/users/users.module.js';

@Module({
  imports: [
    ConfigModule.forRoot({ isGlobal: true }),
    CryptoModule,
    PrismaModule,
    RedisModule,
    HealthModule,
    FamilyModule,
    UsersModule,
    MembersModule,
    RecordsModule,
    MetricsModule,
    FilesModule,
    OcrModule,
    StorageModule,
    ConversationsModule,
    AuthModule,
  ],
  providers: [
    { provide: APP_FILTER, useClass: AllExceptionsFilter },
    { provide: APP_INTERCEPTOR, useClass: ResponseInterceptor },
  ],
})
export class AppModule {}
