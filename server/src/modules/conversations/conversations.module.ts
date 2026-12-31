import { Module } from '@nestjs/common';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import { AiModule } from '../ai/ai.module.js';
import { FamilyModule } from '../family/family.module.js';
import { MembersModule } from '../members/members.module.js';
import { ConversationsController } from './conversations.controller.js';
import { ConversationsService } from './conversations.service.js';

@Module({
  imports: [AiModule, FamilyModule, MembersModule],
  controllers: [ConversationsController],
  providers: [ConversationsService, FamilyAccessGuard],
  exports: [ConversationsService],
})
export class ConversationsModule {}
