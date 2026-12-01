import { DefenderLoss } from '../turf/loop-effect';

/**
 * Hộp thư Ô đất: thông báo theo Trường (mọi Sinh viên của Trường thấy chung).
 * - SIEGED: Ô đất bị Công phá (trừ Độ bền).
 * - LOST: Ô đất bị Trường khác Chiếm mất.
 * - EXPIRING: Ô đất sắp về Trung lập vì chưa Tuần tra.
 */
export type TurfNoticeKind = 'SIEGED' | 'LOST' | 'EXPIRING';

export interface TurfNotice {
  universityId: string;
  kind: TurfNoticeKind;
  title: string;
  body: string;
  hexCount: number;
  arenaId: string | null;
  actorUniversityId: string | null;
}

export const INSERT_TURF_NOTICE_SQL = `
  INSERT INTO public.turf_notifications
    (university_id, kind, title, body, hex_count, arena_id, actor_university_id)
  VALUES ($1, $2, $3, $4, $5, $6, $7)`;

export const noticeParams = (n: TurfNotice) => [
  n.universityId,
  n.kind,
  n.title,
  n.body,
  n.hexCount,
  n.arenaId,
  n.actorUniversityId,
];

/** Thông báo cho các Trường vừa bị Công phá / bị Chiếm mất Ô đất trong một Vòng khép của Trường [attacker]. */
export function siegeNotices(
  losses: DefenderLoss[],
  attacker: { id: string; shortCode: string },
  arena: { id: string; name: string } | null,
): TurfNotice[] {
  const where = arena ? ` tại ${arena.name}` : '';
  const base = { arenaId: arena?.id ?? null, actorUniversityId: attacker.id };
  return losses.flatMap((l) => [
    ...(l.lost > 0
      ? [{
          ...base,
          universityId: l.universityId,
          kind: 'LOST' as const,
          hexCount: l.lost,
          title: 'Mất Ô đất',
          body: `${attacker.shortCode} đã chiếm ${l.lost} Ô đất của trường bạn${where}. Chạy khép vòng ở đó để Công phá giành lại!`,
        }]
      : []),
    ...(l.sieged > 0
      ? [{
          ...base,
          universityId: l.universityId,
          kind: 'SIEGED' as const,
          hexCount: l.sieged,
          title: 'Ô đất đang bị Công phá',
          body: `${attacker.shortCode} vừa Công phá ${l.sieged} Ô đất của trường bạn${where}, Độ bền thấp nhất còn ${l.lowestHp}. Tuần tra ngay để hồi về 100!`,
        }]
      : []),
  ]);
}

export function expiringNotice(universityId: string, count: number, hoursLeft: number): TurfNotice {
  return {
    universityId,
    kind: 'EXPIRING',
    hexCount: count,
    arenaId: null,
    actorUniversityId: null,
    title: 'Ô đất sắp về Trung lập',
    body: `${count} Ô đất của trường bạn sẽ về Trung lập trong khoảng ${hoursLeft} giờ nữa. Tuần tra ngay để giữ đất!`,
  };
}
