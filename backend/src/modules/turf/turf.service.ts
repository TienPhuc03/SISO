import { BadRequestException, Injectable, Logger, NotFoundException, Optional } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import * as h3 from 'h3-js';
import { H3Hexagon } from '../../entities/h3-hexagon.entity';
import { University } from '../../entities/university.entity';
import { User } from '../../entities/user.entity';
import { RunningSession } from '../../entities/running-session.entity';
import { SessionWindow } from '../../entities/session-window.entity';
import { MAX_GPS_ACCURACY_M } from '../telemetry/anti-gigo.service';
import { H3Service, H3_RESOLUTION } from './h3.service';
import { TurfGateway } from '../realtime/turf.gateway';
import { ClaimLoopDto } from './dto/claim-loop.dto';
import { Arena } from '../../entities/arena.entity';
import { ArenaResponseDto, HexagonResponseDto } from './dto/turf-response.dto';
import { applyLoop, HexBefore, HexEffect, lossesByDefender } from './loop-effect';
import { INSERT_TURF_NOTICE_SQL, noticeParams, siegeNotices, TurfNotice } from '../notifications/turf-inbox';
import { PushService, universityTopic } from '../notifications/push.service';

/** Câu báo kết quả Vòng khép, chỉ nêu những tác động có xảy ra. */
export function loopMessage(universityName: string, claimed: number, patrolled: number, sieged: number): string {
  const parts = [
    claimed && `chiếm ${claimed} ô`,
    patrolled && `tuần tra ${patrolled} ô`,
    sieged && `công phá ${sieged} ô (-25 Độ bền)`,
  ].filter(Boolean);
  return `Vòng khép cho ${universityName}: ${parts.join(', ')}.`;
}

/** Màu ô trung lập; khớp CampusColors.neutralHex phía client. */
export const NEUTRAL_HEX_COLOR = '#44FFFFFF';

/** Khung bao khu thi đấu Bình Thạnh; khớp PlayArea phía client. */
export const PLAY_AREA = { minLat: 10.755, maxLat: 10.83, minLng: 106.695, maxLng: 106.745 };

/** Cụm của khu thi đấu Bình Thạnh (Vòng khép không gửi arenaId); khớp COALESCE trong v_campus_live_scores. */
export const PLAY_AREA_CLUSTER = 'NORTH';

/** Ô biên được lệch tối đa bấy nhiêu vòng ô so với ô có điểm GPS (bù sai số GPS ~20 m và điểm thưa ~1 Hz). */
export const ROUTE_MATCH_RING = 1;

const arenaNotFound = () =>
  new NotFoundException({ code: 'ERR_303', message: 'ARENA_NOT_FOUND: Không tìm thấy Đấu trường.' });

/**
 * Khoá các Ô của Vòng khép (theo thứ tự h3_index để hai Vòng khép chồng ô không deadlock) và đọc chủ, Độ bền
 * hiện tại. Ô chưa có dòng thì không trả về (coi như Trung lập).
 */
export const LOCK_HEXES_SQL = `
  SELECT h3_index, owner_university_id, shield_hp FROM public.h3_hexagons
  WHERE h3_index = ANY($1::varchar[])
  ORDER BY h3_index
  FOR UPDATE`;

/**
 * Ghi kết quả đã tính ([applyLoop]) cho cả lô ô trong một câu lệnh. Ô đã thuộc Đấu trường giữ nguyên `arena_id`
 * khi Vòng khép không gửi `arenaId`. Ô bị Công phá (`$5` = false) giữ `last_patrolled_at` của chủ cũ: Công phá
 * không phải Tuần tra hộ, Hao mòn của chủ cũ vẫn tính tiếp.
 */
export const WRITE_LOOP_EFFECTS_SQL = `
  INSERT INTO public.h3_hexagons
    (h3_index, arena_id, owner_university_id, shield_hp, last_patrolled_at, updated_at)
  SELECT t.h3_index, $2::uuid, t.owner_university_id, t.shield_hp,
         CASE WHEN t.refreshed THEN now() END, now()
  FROM unnest($1::varchar[], $3::uuid[], $4::int[], $5::boolean[])
       AS t(h3_index, owner_university_id, shield_hp, refreshed)
  ON CONFLICT (h3_index) DO UPDATE SET
    arena_id = COALESCE(EXCLUDED.arena_id, public.h3_hexagons.arena_id),
    owner_university_id = EXCLUDED.owner_university_id,
    shield_hp = EXCLUDED.shield_hp,
    last_patrolled_at = COALESCE(EXCLUDED.last_patrolled_at, public.h3_hexagons.last_patrolled_at),
    updated_at = EXCLUDED.updated_at`;

@Injectable()
export class TurfService {
  private readonly logger = new Logger(TurfService.name);

  constructor(
    @InjectRepository(H3Hexagon)
    private readonly hexRepository: Repository<H3Hexagon>,
    @InjectRepository(User)
    private readonly userRepository: Repository<User>,
    @InjectRepository(Arena)
    private readonly arenaRepository: Repository<Arena>,
    private readonly h3Service: H3Service,
    private readonly turfGateway: TurfGateway,
    /** Thiếu (test) hoặc tắt FCM thì chỉ ghi Hộp thư, không đẩy thông báo. */
    @Optional() private readonly push?: PushService,
  ) {}

  /**
   * Trạng thái các ô H3. Bỏ trống `arenaId` thì trả toàn bộ ô (client tải một lần, ticket #6).
   * `arenaId` không tồn tại → 404 ERR_303.
   */
  async getArenaHexagons(arenaId?: string): Promise<HexagonResponseDto[]> {
    if (arenaId && !(await this.arenaRepository.exists({ where: { id: arenaId } }))) {
      throw arenaNotFound();
    }

    const hexes = await this.hexRepository.find({
      where: arenaId ? { arena_id: arenaId } : {},
      relations: ['ownerUniversity'],
    });

    return hexes.map((h) => ({
      h3Index: h.h3_index,
      arenaId: h.arena_id ?? null,
      ownerUniversityId: h.owner_university_id ?? null,
      universityCode: h.ownerUniversity?.short_code ?? null,
      hexColor: h.ownerUniversity?.hex_color ?? NEUTRAL_HEX_COLOR,
      shieldHp: h.shield_hp,
      lastPatrolledAt: h.last_patrolled_at,
    }));
  }

  /** Danh sách Đấu trường đang hoạt động, kèm số ô đếm thật và ranh giới GeoJSON. */
  async getArenas(): Promise<ArenaResponseDto[]> {
    const arenas = await this.arenaRepository.find({
      where: { is_active: true },
      order: { name: 'ASC' },
    });

    // Chỉ vài Đấu trường nên đếm từng cái là đủ, không cần GROUP BY.
    return Promise.all(
      arenas.map(async (a) => ({
        id: a.id,
        name: a.name,
        description: a.description ?? null,
        clusterCode: a.cluster_code ?? null,
        hexCount: await this.hexRepository.count({ where: { arena_id: a.id } }),
        boundary: a.boundary_polygon ?? null,
      })),
    );
  }

  async claimLoop(userId: string, dto: ClaimLoopDto) {
    const user = await this.userRepository.findOne({
      where: { id: userId },
      relations: ['university'],
    });

    if (!user || !user.university) {
      throw new NotFoundException('Không tìm thấy thông tin trường của sinh viên.');
    }

    // 1. Tính toán tất cả các ô H3 nằm trong vòng khép kín
    const claimedHexIndexes = this.h3Service.calculateEnclosedHexes(dto.boundaryH3Indexes);
    const arena = await this.assertInsideArena(claimedHexIndexes, dto.arenaId);
    await this.assertSameCluster(user.university.district, arena?.cluster_code ?? PLAY_AREA_CLUSTER);

    const uni = user.university;
    // Sắp xếp để hai Vòng khép chồng ô luôn khoá ô theo cùng thứ tự, tránh deadlock.
    const cells = [...claimedHexIndexes].sort();

    // 2. Ghi đất, Km, Hộp thư và lịch sử phiên chạy cùng một transaction: lỗi ở bước nào cũng không để lại dữ liệu dở dang.
    const { km, effects, notices } = await this.hexRepository.manager.transaction(async (tx) => {
      // Khoá dòng Phiên chạy: hai lần gửi cùng lúc không thể cộng Km hai lần.
      const session = await tx.findOne(RunningSession, {
        where: { id: dto.sessionId, user_id: userId },
        lock: { mode: 'pessimistic_write' },
      });
      this.assertClaimable(session);
      // Đọc vệt sau khi khoá Phiên chạy: không còn cửa sổ nào ghi thêm vào giữa lúc đối chiếu.
      const windows = await tx.find(SessionWindow, { where: { session_id: session.id } });
      this.assertBoundaryOnRoute(dto.boundaryH3Indexes, windows);

      // Chiếm Ô Trung lập, Tuần tra Ô của mình, Công phá (-25 Độ bền) Ô của Trường khác.
      const before: HexBefore[] = (await tx.query(LOCK_HEXES_SQL, [cells])) ?? [];
      const effects = applyLoop(cells, before, uni.id);
      await tx.query(WRITE_LOOP_EFFECTS_SQL, [
        effects.map((e) => e.h3Index),
        dto.arenaId || null,
        effects.map((e) => e.ownerId),
        effects.map((e) => e.shieldHp),
        effects.map((e) => e.kind !== 'sieged'),
      ]);

      const notices = siegeNotices(
        lossesByDefender(effects, uni.id),
        { id: uni.id, shortCode: uni.short_code },
        arena ? { id: arena.id, name: arena.name } : null,
      );
      for (const n of notices) await tx.query(INSERT_TURF_NOTICE_SQL, noticeParams(n));

      // Km lấy từ quãng đường server đã tự cộng khi kiểm định (hợp đồng #3).
      const km = session.distance_meters / 1000.0;
      await tx.increment(University, { id: uni.id }, 'total_season_km', km);
      await tx.increment(User, { id: user.id }, 'personal_km', km);

      await tx.update(RunningSession, session.id, {
        status: 'COMPLETED',
        session_type: 'ARENA_LOOP',
        hex_count: effects.length,
        finished_at: new Date(),
      });
      return { km, effects, notices };
    });

    // 3. Chỉ broadcast sau khi đã commit, để client không đổi màu theo dữ liệu chưa được lưu.
    const won = effects.filter((e) => e.kind !== 'sieged').map((e) => e.h3Index);
    const sieged = effects.filter((e) => e.kind === 'sieged');
    this.turfGateway.broadcastHexClaimed({
      universityId: uni.id,
      universityCode: uni.short_code,
      hexColor: uni.hex_color,
      claimedHexes: won,
      siegedHexes: sieged.map((e) => ({ h3Index: e.h3Index, shieldHp: e.shieldHp })),
      arenaId: dto.arenaId || null,
      claimedAt: new Date().toISOString(),
    });
    this.turfGateway.broadcastLeaderboardChanged(uni.id);
    this.announce(notices);

    const count = (kind: HexEffect['kind']) => effects.filter((e) => e.kind === kind).length;
    const claimedCount = count('claimed');
    const patrolledCount = count('patrolled');
    const siegedCount = sieged.length;
    return {
      message: loopMessage(uni.name, claimedCount, patrolledCount, siegedCount),
      claimedCount,
      patrolledCount,
      siegedCount,
      claimedHexes: effects.filter((e) => e.kind === 'claimed').map((e) => e.h3Index),
      addedKm: Number(km.toFixed(2)),
    };
  }

  /** Báo Trường bị Công phá / mất đất: app đang mở tải lại Hộp thư, app đóng nhận thông báo đẩy. Lỗi không làm hỏng Vòng khép. */
  private announce(notices: TurfNotice[]) {
    for (const universityId of new Set(notices.map((n) => n.universityId))) {
      this.turfGateway.broadcastTurfNotification(universityId);
    }
    for (const n of notices) {
      this.push
        ?.sendToTopic(universityTopic(n.universityId), n.title, n.body, { type: `turf_${n.kind.toLowerCase()}` })
        .catch((e) => this.logger.error(`Gửi thông báo ${n.kind} cho trường ${n.universityId} lỗi: ${e}`));
    }
  }

  /**
   * Mọi ô chiếm (biên + bên trong) phải nằm trong Đấu trường `arenaId` (tâm ô trong ranh giới, cùng cách
   * seed), hoặc trong khu thi đấu nếu không gửi `arenaId` / Đấu trường chưa có ranh giới.
   */
  private async assertInsideArena(cells: string[], arenaId?: string): Promise<Arena | null> {
    let inside = (cell: string) => {
      const [lat, lng] = h3.cellToLatLng(cell);
      return lat >= PLAY_AREA.minLat && lat <= PLAY_AREA.maxLat && lng >= PLAY_AREA.minLng && lng <= PLAY_AREA.maxLng;
    };
    let arena: Arena | null = null;
    if (arenaId) {
      arena = await this.arenaRepository.findOne({ where: { id: arenaId, is_active: true } });
      if (!arena) throw arenaNotFound(); // Đấu trường đã tắt coi như không tồn tại, khớp getArenas
      if (arena.boundary_polygon) {
        const arenaCells = new Set(h3.polygonToCells(arena.boundary_polygon.coordinates, H3_RESOLUTION, true));
        inside = (cell) => arenaCells.has(cell);
      }
    }
    if (!cells.every(inside)) {
      throw new BadRequestException({
        code: 'ERR_304',
        message: arenaId
          ? 'OUT_OF_ARENA: Vòng chạy có ô nằm ngoài Đấu trường.'
          : 'OUT_OF_ARENA: Vòng chạy có ô nằm ngoài khu thi đấu Bình Thạnh.',
      });
    }
    return arena;
  }

  /** Chỉ Sinh viên cùng Cụm mới tác động lên Ô đất của Đấu trường; Cụm khác thì Phiên chạy chỉ là Chạy tự do. */
  private async assertSameCluster(district: string | null, arenaCluster: string): Promise<void> {
    const [row] = district
      ? await this.arenaRepository.manager.query(`SELECT cluster_code FROM public.districts WHERE name = $1`, [district])
      : [];
    if (row?.cluster_code !== arenaCluster) {
      throw new BadRequestException({
        code: 'ERR_306',
        message: 'OTHER_CLUSTER: Đấu trường thuộc Cụm khác; Phiên chạy này chỉ được cộng km (Chạy tự do).',
      });
    }
  }

  /**
   * Mọi ô biên phải nằm trong ROUTE_MATCH_RING vòng ô quanh một điểm GPS đáng tin của Phiên chạy.
   * Lúc Tạm dừng không có cửa sổ nên không có điểm: biên vắt qua quãng đi xe sẽ không khớp.
   */
  private assertBoundaryOnRoute(boundary: string[], windows: Pick<SessionWindow, 'gps_points'>[]): void {
    const nearRoute = new Set(
      windows
        .flatMap((w) => w.gps_points)
        .filter((p) => p.accuracy >= 0 && p.accuracy <= MAX_GPS_ACCURACY_M)
        .flatMap((p) => h3.gridDisk(h3.latLngToCell(p.lat, p.lng, H3_RESOLUTION), ROUTE_MATCH_RING)),
    );
    if (!boundary.every((cell) => nearRoute.has(cell))) {
      throw new BadRequestException({
        code: 'ERR_305',
        message: 'ROUTE_MISMATCH: Đường biên vòng khép không khớp vệt GPS của Phiên chạy.',
      });
    }
  }

  /** Chỉ Phiên chạy còn ACTIVE của chính Sinh viên mới được dùng để chiếm đất, và chỉ một lần. */
  private assertClaimable(session: RunningSession | null): void {
    if (!session) {
      throw new NotFoundException({
        code: 'ERR_204',
        message: 'SESSION_NOT_FOUND: Không tìm thấy Phiên chạy.',
      });
    }
    if (session.status === 'REJECTED') {
      throw new BadRequestException({
        code: session.rejection_reason ?? 'ERR_202',
        message: 'SESSION_REJECTED: Phiên chạy đã bị loại, không thể chiếm đất.',
      });
    }
    if (session.status !== 'ACTIVE') {
      throw new NotFoundException({
        code: 'ERR_204',
        message: 'SESSION_NOT_FOUND: Phiên chạy đã kết thúc.',
      });
    }
  }
}
