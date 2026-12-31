import { Module } from '@nestjs/common';
import { FamilyService } from './family.service.js';

@Module({
  providers: [FamilyService],
  exports: [FamilyService],
})
export class FamilyModule {}
