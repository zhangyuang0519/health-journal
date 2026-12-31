import { Module } from '@nestjs/common';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import { FamilyModule } from '../family/family.module.js';
import { MembersController } from './members.controller.js';
import { MembersService } from './members.service.js';

@Module({
  imports: [FamilyModule],
  controllers: [MembersController],
  providers: [MembersService, FamilyAccessGuard],
  exports: [MembersService],
})
export class MembersModule {}
