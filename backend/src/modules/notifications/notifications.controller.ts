import { Controller, Get, HttpCode, Post, Request, UseGuards } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { BaseResponseDto } from '../../common/dto/base-response.dto';
import { JwtAuthGuard } from '../auth/jwt-auth.guard';
import { InboxService } from './inbox.service';

@ApiTags('Notifications')
@Controller('api/v1/notifications')
@UseGuards(JwtAuthGuard)
@ApiBearerAuth()
export class NotificationsController {
  constructor(private readonly inbox: InboxService) {}

  @Get()
  @ApiOperation({ summary: 'Hộp thư Ô đất của Trường mình: bị Công phá, bị Chiếm mất, sắp về Trung lập (mới nhất trước)' })
  async list(@Request() req) {
    return BaseResponseDto.ok('Hộp thư Ô đất.', await this.inbox.list(req.user.userId));
  }

  @Post('read')
  @HttpCode(200)
  @ApiOperation({ summary: 'Đánh dấu đã đọc hết Hộp thư' })
  async markRead(@Request() req) {
    await this.inbox.markRead(req.user.userId);
    return BaseResponseDto.ok('Đã đọc Hộp thư.', null);
  }
}
