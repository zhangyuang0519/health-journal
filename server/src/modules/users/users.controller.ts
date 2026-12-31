import {
  Body,
  Controller,
  Get,
  NotFoundException,
  Put,
} from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import {
  CurrentUser,
  type AuthUser,
} from '../../common/decorators/current-user.decorator.js';
import { SetCurrentMemberDto } from './dto/set-current-member.dto.js';
import { UsersService } from './users.service.js';

@ApiTags('用户')
@ApiBearerAuth()
@Controller('me')
export class UsersController {
  constructor(private readonly users: UsersService) {}

  @Get()
  @ApiOperation({ summary: '当前登录用户信息（需登录）' })
  async me(@CurrentUser() authUser: AuthUser) {
    const user = await this.users.findById(authUser.id);
    if (!user || user.deletedAt) {
      throw new NotFoundException({ code: 'USER_NOT_FOUND', message: '用户不存在' });
    }
    return this.users.toPublic(user);
  }

  @Put('current-member')
  @ApiOperation({ summary: '切换当前成员（每个账号各自维护，成员须属于当前家庭）' })
  async setCurrentMember(
    @CurrentUser() authUser: AuthUser,
    @Body() dto: SetCurrentMemberDto,
  ) {
    return this.users.setCurrentMember(authUser.id, BigInt(dto.memberId));
  }
}
