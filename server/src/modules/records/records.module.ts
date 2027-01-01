import { Module } from '@nestjs/common';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import { FamilyModule } from '../family/family.module.js';
import { MembersModule } from '../members/members.module.js';
import { RecordsController } from './records.controller.js';
import { RecordsService } from './records.service.js';
import { TrendController } from './trend.controller.js';
import { TrendService } from './trend.service.js';

@Module({
  imports: [FamilyModule, MembersModule],
  controllers: [RecordsController, TrendController],
  providers: [RecordsService, TrendService, FamilyAccessGuard],
  exports: [RecordsService],
})
export class RecordsModule {}
