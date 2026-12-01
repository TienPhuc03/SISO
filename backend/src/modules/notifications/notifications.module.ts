import { Module } from '@nestjs/common';
import { PushService } from './push.service';
import { PatrolReminderService } from './patrol-reminder.service';
import { InboxService } from './inbox.service';
import { NotificationsController } from './notifications.controller';
import { RealtimeModule } from '../realtime/realtime.module';

@Module({
  imports: [RealtimeModule],
  controllers: [NotificationsController],
  providers: [PushService, PatrolReminderService, InboxService],
  exports: [PushService],
})
export class NotificationsModule {}
