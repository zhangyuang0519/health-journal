import { Body, Controller, Post, UseGuards } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import {
  CurrentUser,
  type AuthUser,
} from '../../common/decorators/current-user.decorator.js';
import { CurrentFamily } from '../../common/decorators/current-family.decorator.js';
import { FamilyAccessGuard } from '../../common/guards/family-access.guard.js';
import type { FamilyMembership } from '../family/family.service.js';
import { MembersService } from '../members/members.service.js';
import { CompleteUploadDto } from './dto/complete-upload.dto.js';
import { CreateUploadTicketDto } from './dto/create-upload-ticket.dto.js';
import { FilesService } from './files.service.js';

@ApiTags('文件上传')
@ApiBearerAuth()
@UseGuards(FamilyAccessGuard)
@Controller('files')
export class FilesController {
  constructor(
    private readonly files: FilesService,
    private readonly members: MembersService,
  ) {}

  @Post('upload-ticket')
  @ApiOperation({
    summary: '申请直传凭证（限成员目录、≤10MB、15 分钟有效；PUT 上传到返回的 uploadUrl）',
  })
  async uploadTicket(
    @CurrentFamily() family: FamilyMembership,
    @Body() dto: CreateUploadTicketDto,
  ) {
    const member = await this.members.getForFamily(
      family.familyId,
      BigInt(dto.member_id),
    );
    return this.files.createUploadTicket(family.familyId, member.id, dto);
  }

  @Post('complete')
  @ApiOperation({
    summary: '确认上传完成：校验对象存在/大小/SHA-256 并登记文件元数据',
  })
  async complete(
    @CurrentFamily() family: FamilyMembership,
    @CurrentUser() user: AuthUser,
    @Body() dto: CompleteUploadDto,
  ) {
    const member = await this.members.getForFamily(
      family.familyId,
      BigInt(dto.member_id),
    );
    return this.files.completeUpload(
      family.familyId,
      member.id,
      user.id,
      dto,
    );
  }
}
