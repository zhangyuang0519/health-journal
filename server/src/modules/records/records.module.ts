import { Module } from '@nestjs/common';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import { FamilyModule } from '../family/family.module.js';
import { MembersModule } from '../members/members.module.js';
import { RecordsController } from './records.controller.js';
import { RecordsService } from './records.service.js';

@Module({
  imports: [FamilyModule, MembersModule],
  controllers: [RecordsController],
  providers: [RecordsService, FamilyAccessGuard],
  exports: [RecordsService],
})
export class RecordsModule {}
