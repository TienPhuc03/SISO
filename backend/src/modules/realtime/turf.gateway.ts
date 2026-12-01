import {
  WebSocketGateway,
  WebSocketServer,
  OnGatewayConnection,
  OnGatewayDisconnect,
  SubscribeMessage,
  MessageBody,
} from '@nestjs/websockets';
import { Server, Socket } from 'socket.io';
import { Logger } from '@nestjs/common';

@WebSocketGateway({
  cors: {
    origin: '*',
  },
  namespace: '/turf-ws',
})
export class TurfGateway implements OnGatewayConnection, OnGatewayDisconnect {
  private readonly logger = new Logger(TurfGateway.name);

  @WebSocketServer()
  server: Server;

  handleConnection(client: Socket) {
    this.logger.log(`Client kết nối WebSocket: ${client.id}`);
  }

  handleDisconnect(client: Socket) {
    this.logger.log(`Client ngắt kết nối WebSocket: ${client.id}`);
  }

  /**
   * Phát sự kiện đổi màu các ô lục giác H3 tới toàn bộ ứng dụng sinh viên.
   * `claimedHexes`: Ô vừa Chiếm hoặc Tuần tra (về Trường này, Độ bền 100).
   * `siegedHexes`: Ô bị Công phá, vẫn thuộc chủ cũ, chỉ đổi Độ bền.
   */
  broadcastHexClaimed(payload: {
    universityId: string;
    universityCode: string;
    hexColor: string;
    claimedHexes: string[];
    siegedHexes: { h3Index: string; shieldHp: number }[];
    arenaId: string | null;
    /** ISO 8601. */
    claimedAt: string;
  }) {
    this.logger.log(
      `[Broadcast] Trường ${payload.universityCode}: ${payload.claimedHexes.length} ô chiếm/tuần tra, ${payload.siegedHexes.length} ô công phá.`,
    );
    this.server.emit('hex_claimed', payload);
  }

  /**
   * Hộp thư của Trường [universityId] có thông báo mới. Chỉ gửi id (socket không cần đăng nhập):
   * app của Trường đó tự tải lại qua REST có JWT.
   */
  broadcastTurfNotification(universityId: string) {
    this.server.emit('turf_notification', { universityId });
  }

  /** Km của Trường [universityId] vừa đổi: app tải lại bảng xếp hạng và top người chạy (REST có JWT). */
  broadcastLeaderboardChanged(universityId: string) {
    this.server.emit('leaderboard_changed', { universityId });
  }

  @SubscribeMessage('ping')
  handlePing(@MessageBody() data: string): string {
    return 'pong';
  }
}
