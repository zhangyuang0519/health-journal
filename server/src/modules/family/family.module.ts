import { Module } from '@nestjs/common';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import { FamilyController } from './family.controller.js';
import { FamilyService } from './family.service.js';

@Module({
  controllers: [FamilyController],
  providers: [FamilyService, FamilyAccessGuard],
  exports: [FamilyService],
})
export class FamilyModule {}
