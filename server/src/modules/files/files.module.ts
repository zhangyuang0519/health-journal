import { Module } from '@nestjs/common';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import { FamilyModule } from '../family/family.module.js';
import { MembersModule } from '../members/members.module.js';
import { FilesController } from './files.controller.js';
import { FilesService } from './files.service.js';

@Module({
  imports: [FamilyModule, MembersModule],
  controllers: [FilesController],
  providers: [FilesService, FamilyAccessGuard],
  exports: [FilesService],
})
export class FilesModule {}
