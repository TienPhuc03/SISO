import { Injectable } from '@nestjs/common';
import { DataSource } from 'typeorm';
import { TurfNoticeKind } from './turf-inbox';

export interface InboxItem {
  id: string;
  kind: TurfNoticeKind;
  title: string;
  body: string;
  hexCount: number;
  arenaId: string | null;
  /** Mã Trường đã Công phá / Chiếm; null với thông báo Hao mòn. */
  actorCode: string | null;
  createdAt: Date;
  unread: boolean;
}

export interface Inbox {
  unreadCount: number;
  items: InboxItem[];
}

/** Lần đọc Hộp thư gần nhất; chưa đọc lần nào thì tính từ lúc tạo tài khoản (không báo dồn thông báo cũ của Trường). */
const READ_MARK = `COALESCE(u.notifications_read_at, u.created_at)`;

/** Hộp thư Ô đất của Trường người dùng (mọi Sinh viên cùng Trường thấy chung; mốc đã đọc tính riêng từng người). */
@Injectable()
export class InboxService {
  constructor(private readonly dataSource: DataSource) {}

  async list(userId: string, limit = 50): Promise<Inbox> {
    const items: InboxItem[] = await this.dataSource.query(
      `SELECT n.id, n.kind, n.title, n.body, n.hex_count AS "hexCount", n.arena_id AS "arenaId",
              a.short_code AS "actorCode", n.created_at AS "createdAt",
              n.created_at > ${READ_MARK} AS unread
       FROM public.users u
       JOIN public.turf_notifications n ON n.university_id = u.university_id
       LEFT JOIN public.universities a ON a.id = n.actor_university_id
       WHERE u.id = $1
       ORDER BY n.created_at DESC
       LIMIT $2`,
      [userId, limit],
    );
    const [{ count }] = await this.dataSource.query(
      `SELECT count(n.*)::int AS count
       FROM public.users u
       JOIN public.turf_notifications n ON n.university_id = u.university_id AND n.created_at > ${READ_MARK}
       WHERE u.id = $1`,
      [userId],
    );
    return { unreadCount: count, items };
  }

  async markRead(userId: string): Promise<void> {
    await this.dataSource.query(`UPDATE public.users SET notifications_read_at = now() WHERE id = $1`, [userId]);
  }
}
