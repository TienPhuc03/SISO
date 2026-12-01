import * as h3 from 'h3-js';
import { GpsPoint } from '../../entities/session-window.entity';
import { MAX_HUMAN_SPEED_MPS } from './anti-gigo.service';

/** Hai điểm cách nhau lâu hơn mức này (Tạm dừng hoặc mất tín hiệu) thì vẽ thành hai đoạn riêng. */
export const ROUTE_GAP_MS = 15_000;

/**
 * Sai số tối đa của điểm được lưu và vẽ Đường chạy. Cao hơn ngưỡng 20 m của Cổng Động học vì GPS trong hẻm
 * thường nhiễu 20–40 m; nếu bỏ hết thì Đường chạy đứt từng đoạn. Vòng khép vẫn tự lọc ≤ 20 m ở TurfService.
 */
export const MAX_ROUTE_ACCURACY_M = 50;

const trusted = (p: GpsPoint) => p.accuracy >= 0 && p.accuracy <= MAX_ROUTE_ACCURACY_M;

export interface MultiLineString {
  type: 'MultiLineString';
  coordinates: number[][][];
}

/**
 * Ghép vệt GPS của các cửa sổ thành Đường chạy GeoJSON ([lng, lat]), tách đoạn ở chỗ ngắt > [gapMs].
 * Bỏ điểm sai số âm hoặc > [MAX_ROUTE_ACCURACY_M] và đoạn chỉ có một điểm.
 */
export function buildRoute(windows: { gps_points: GpsPoint[] }[], gapMs = ROUTE_GAP_MS): MultiLineString {
  const points = windows
    .flatMap((w) => w.gps_points)
    .filter(trusted)
    .sort((a, b) => a.timestamp - b.timestamp);

  const segments: number[][][] = [];
  let current: number[][] = [];
  let lastTs = -Infinity;
  for (const p of points) {
    if (p.timestamp - lastTs > gapMs && current.length) {
      segments.push(current);
      current = [];
    }
    current.push([p.lng, p.lat]);
    lastTs = p.timestamp;
  }
  segments.push(current);

  return { type: 'MultiLineString', coordinates: segments.filter((s) => s.length >= 2) };
}

/**
 * Chỉ giữ điểm GPS đáng tin và đi tới được từ điểm giữ trước đó với tốc độ ≤ sức người.
 * [anchor] là điểm cuối đã lưu của Cửa sổ trước (null ở Cửa sổ đầu). Điểm bị bỏ không làm điểm neo,
 * nên toạ độ bịa / dịch chuyển tức thời không kéo được Đường chạy đi xa; GPS nhiễu một điểm tự hồi phục.
 * Ngưỡng nới thêm đúng sai số GPS của hai điểm (không tích luỹ qua các bước): GPS 1 Hz nhiễu 10–15 m mà
 * không nới thì gate này loại gần hết điểm (đã mô phỏng: chỉ giữ 1/3–1/2). Mỗi bước vẫn bị chặn bởi
 * sai số ≤ 50 m, nên dịch chuyển bịa tối đa ~100 m thêm mỗi bước.
 */
export function filterPlausiblePoints(points: GpsPoint[], anchor: GpsPoint | null): GpsPoint[] {
  const kept: GpsPoint[] = [];
  let last = anchor;
  for (const p of points.filter(trusted).sort((a, b) => a.timestamp - b.timestamp)) {
    if (last) {
      const meters = h3.greatCircleDistance([last.lat, last.lng], [p.lat, p.lng], h3.UNITS.m);
      const seconds = (p.timestamp - last.timestamp) / 1000;
      const slack = p.accuracy + last.accuracy;
      if (seconds < 0 || meters > MAX_HUMAN_SPEED_MPS * seconds + slack) continue;
    }
    kept.push(p);
    last = p;
  }
  return kept;
}
