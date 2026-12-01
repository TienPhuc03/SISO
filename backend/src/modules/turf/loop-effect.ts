/** Mỗi Vòng khép Công phá trừ bấy nhiêu Độ bền của Ô đất Trường khác (GLOSSARY: Công phá). */
export const SIEGE_DAMAGE = 25;
export const FULL_SHIELD_HP = 100;

/**
 * - `claimed`: Ô về tay Trường người chạy, Độ bền 100 (Ô Trung lập, hoặc Công phá làm Độ bền về 0).
 * - `patrolled`: Ô vốn của Trường người chạy, Độ bền hồi về 100.
 * - `sieged`: Ô của Trường khác bị trừ [SIEGE_DAMAGE] nhưng chưa về 0, vẫn thuộc chủ cũ.
 */
export type HexEffectKind = 'claimed' | 'patrolled' | 'sieged';

/** Trạng thái Ô trong DB trước Vòng khép (Ô chưa có dòng nào coi như Trung lập). */
export interface HexBefore {
  h3_index: string;
  owner_university_id: string | null;
  shield_hp: number;
}

export interface HexEffect {
  h3Index: string;
  kind: HexEffectKind;
  /** Chủ sau Vòng khép. */
  ownerId: string;
  shieldHp: number;
  /** Chủ trước Vòng khép; null = Trung lập. */
  previousOwnerId: string | null;
}

/** Tác động của một Vòng khép của Trường [claimerId] lên từng ô [cells] (GLOSSARY: Chiếm, Tuần tra, Công phá). */
export function applyLoop(cells: string[], before: HexBefore[], claimerId: string): HexEffect[] {
  const current = new Map(before.map((h) => [h.h3_index, h]));
  return cells.map((h3Index) => {
    const hex = current.get(h3Index);
    const owner = hex?.owner_university_id ?? null;
    const full = { h3Index, ownerId: claimerId, shieldHp: FULL_SHIELD_HP, previousOwnerId: owner };
    if (owner === null) return { ...full, kind: 'claimed' };
    if (owner === claimerId) return { ...full, kind: 'patrolled' };
    const left = hex!.shield_hp - SIEGE_DAMAGE;
    return left > 0
      ? { h3Index, kind: 'sieged', ownerId: owner, shieldHp: left, previousOwnerId: owner }
      : { ...full, kind: 'claimed' };
  });
}

/** Số Ô mỗi Trường phòng thủ bị Công phá / bị Chiếm mất trong một Vòng khép, để báo vào Hộp thư của Trường đó. */
export interface DefenderLoss {
  universityId: string;
  sieged: number;
  lost: number;
  /** Độ bền thấp nhất trong các Ô bị Công phá còn giữ được; null nếu không có. */
  lowestHp: number | null;
}

export function lossesByDefender(effects: HexEffect[], claimerId: string): DefenderLoss[] {
  const byUni = new Map<string, DefenderLoss>();
  for (const e of effects) {
    const defender = e.previousOwnerId;
    if (defender === null || defender === claimerId) continue;
    const loss = byUni.get(defender) ?? { universityId: defender, sieged: 0, lost: 0, lowestHp: null };
    if (e.kind === 'sieged') {
      loss.sieged++;
      loss.lowestHp = Math.min(loss.lowestHp ?? FULL_SHIELD_HP, e.shieldHp);
    } else {
      loss.lost++;
    }
    byUni.set(defender, loss);
  }
  return [...byUni.values()];
}
