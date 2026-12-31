import { Module } from '@nestjs/common';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import { FamilyModule } from '../family/family.module.js';
import { HealthItemsController } from './health-items/health-items.controller.js';
import { HealthItemsService } from './health-items/health-items.service.js';
import { MembersController } from './members.controller.js';
import { MembersService } from './members.service.js';

@Module({
  imports: [FamilyModule],
  controllers: [MembersController, HealthItemsController],
  providers: [MembersService, HealthItemsService, FamilyAccessGuard],
  exports: [MembersService, HealthItemsService],
})
export class MembersModule {}
