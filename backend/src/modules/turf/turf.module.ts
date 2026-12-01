import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { TurfController } from './turf.controller';
import { TurfService } from './turf.service';
import { H3Service } from './h3.service';
import { H3Hexagon } from '../../entities/h3-hexagon.entity';
import { User } from '../../entities/user.entity';
import { Arena } from '../../entities/arena.entity';
import { RealtimeModule } from '../realtime/realtime.module';
import { NotificationsModule } from '../notifications/notifications.module';

@Module({
  imports: [
    TypeOrmModule.forFeature([H3Hexagon, User, Arena]),
    RealtimeModule,
    NotificationsModule,
  ],
  controllers: [TurfController],
  providers: [TurfService, H3Service],
  exports: [TurfService, H3Service],
})
export class TurfModule {}
