import 'package:flutter_test/flutter_test.dart';
import 'package:siso_project/src/features/tracking/data/raw_sensor_streams.dart';

final _now = DateTime.utc(2026, 11, 30, 13, 45);
const _ms = Duration(milliseconds: 1);

void main() {
  test('giờ cảm biến trễ 204 s (đo ngày 30/11) được đưa về giờ thật', () {
    final clock = SensorClock();
    const lag = Duration(seconds: 204);
    for (var i = 0; i < 100; i++) {
      final now = _now.add(_ms * 20 * i);
      expect(clock.toWallClock(now.subtract(lag), now), now);
    }
  });

  test('mẫu về dồn cục trễ 300 ms vẫn giữ giờ và khoảng cách gốc', () {
    final clock = SensorClock();
    for (var i = 0; i < 10; i++) {
      clock.toWallClock(_now.add(_ms * 20 * i), _now.add(_ms * 20 * i));
    }
    // 5 mẫu tiếp theo về cùng lúc, trễ 300 ms.
    final arrived = _now.add(_ms * 500);
    final got = [for (var i = 10; i < 15; i++) clock.toWallClock(_now.add(_ms * 20 * i), arrived)];
    expect(got, [for (var i = 10; i < 15; i++) _now.add(_ms * 20 * i)]);
  });

  test('máy ngủ 90 s (giờ cảm biến đứng yên, giờ thật vẫn chạy): sau 1 s bám lại giờ thật', () {
    final clock = SensorClock();
    for (var i = 0; i < 50; i++) {
      clock.toWallClock(_now.add(_ms * 20 * i), _now.add(_ms * 20 * i));
    }
    const slept = Duration(seconds: 90);
    late DateTime last, lastNow;
    for (var i = 50; i < 150; i++) {
      final sensor = _now.add(_ms * 20 * i);
      lastNow = sensor.add(slept);
      last = clock.toWallClock(sensor, lastNow);
    }
    expect(last, lastNow);
  });
}
