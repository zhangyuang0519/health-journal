import { Module } from '@nestjs/common';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import { FamilyModule } from '../family/family.module.js';
import { MembersModule } from '../members/members.module.js';
import { OcrController } from './ocr.controller.js';
import { OcrQueueService } from './ocr-queue.service.js';
import { OcrRecognizerService } from './ocr-recognizer.service.js';
import { OcrService } from './ocr.service.js';

@Module({
  imports: [FamilyModule, MembersModule],
  controllers: [OcrController],
  providers: [
    OcrService,
    OcrQueueService,
    OcrRecognizerService,
    FamilyAccessGuard,
  ],
  exports: [OcrService],
})
export class OcrModule {}
