import { applyLoop, lossesByDefender, SIEGE_DAMAGE } from './loop-effect';

const UTH = 'uth';
const UEF = 'uef';
const HUTECH = 'hutech';

describe('applyLoop: Chiếm, Tuần tra, Công phá (GLOSSARY)', () => {
  it('Ô Trung lập (chưa có dòng hoặc không chủ): Chiếm ngay, Độ bền 100', () => {
    const [missing, neutral] = applyLoop(['a', 'b'], [{ h3_index: 'b', owner_university_id: null, shield_hp: 0 }], UEF);
    expect(missing).toEqual({ h3Index: 'a', kind: 'claimed', ownerId: UEF, shieldHp: 100, previousOwnerId: null });
    expect(neutral).toMatchObject({ kind: 'claimed', ownerId: UEF, shieldHp: 100 });
  });

  it('Ô của chính Trường mình: Tuần tra, Độ bền hồi về 100', () => {
    const [e] = applyLoop(['a'], [{ h3_index: 'a', owner_university_id: UEF, shield_hp: 50 }], UEF);
    expect(e).toMatchObject({ kind: 'patrolled', ownerId: UEF, shieldHp: 100 });
  });

  it('Ô của Trường khác Độ bền 100: Công phá còn 75, KHÔNG đổi chủ (lỗi cũ: Chiếm ngay)', () => {
    const [e] = applyLoop(['a'], [{ h3_index: 'a', owner_university_id: UTH, shield_hp: 100 }], UEF);
    expect(e).toEqual({ h3Index: 'a', kind: 'sieged', ownerId: UTH, shieldHp: 100 - SIEGE_DAMAGE, previousOwnerId: UTH });
  });

  it('4 lần Công phá liên tiếp mới Chiếm được Ô Độ bền 100', () => {
    let hp = 100;
    let owner = UTH;
    const kinds: string[] = [];
    for (let i = 0; i < 4; i++) {
      const [e] = applyLoop(['a'], [{ h3_index: 'a', owner_university_id: owner, shield_hp: hp }], UEF);
      kinds.push(e.kind);
      hp = e.shieldHp;
      owner = e.ownerId;
    }
    expect(kinds).toEqual(['sieged', 'sieged', 'sieged', 'claimed']);
    expect(owner).toBe(UEF);
    expect(hp).toBe(100);
  });

  it('Ô đã Hao mòn còn 50: 2 lần Công phá là Chiếm', () => {
    const [first] = applyLoop(['a'], [{ h3_index: 'a', owner_university_id: UTH, shield_hp: 50 }], UEF);
    expect(first).toMatchObject({ kind: 'sieged', shieldHp: 25 });
    const [second] = applyLoop(['a'], [{ h3_index: 'a', owner_university_id: UTH, shield_hp: 25 }], UEF);
    expect(second).toMatchObject({ kind: 'claimed', ownerId: UEF, shieldHp: 100, previousOwnerId: UTH });
  });
});

describe('lossesByDefender', () => {
  it('gom theo Trường bị mất: số Ô bị Công phá, bị Chiếm, Độ bền thấp nhất; bỏ Ô Trung lập và Ô của mình', () => {
    const effects = applyLoop(
      ['n', 'own', 'u1', 'u2', 'h1'],
      [
        { h3_index: 'own', owner_university_id: UEF, shield_hp: 80 },
        { h3_index: 'u1', owner_university_id: UTH, shield_hp: 100 },
        { h3_index: 'u2', owner_university_id: UTH, shield_hp: 50 },
        { h3_index: 'h1', owner_university_id: HUTECH, shield_hp: 25 },
      ],
      UEF,
    );
    expect(lossesByDefender(effects, UEF)).toEqual([
      { universityId: UTH, sieged: 2, lost: 0, lowestHp: 25 },
      { universityId: HUTECH, sieged: 0, lost: 1, lowestHp: null },
    ]);
  });
});
