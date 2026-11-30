import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Một mẫu gia tốc kế thô (m/s², có trọng lực) kèm giờ của cảm biến.
class AccelReading {
  const AccelReading({required this.x, required this.y, required this.z, required this.timestamp});

  final double x;
  final double y;
  final double z;
  final DateTime timestamp;
}

/// Một lần nhận vị trí GPS thô.
class GpsReading {
  const GpsReading({
    required this.lat,
    required this.lng,
    required this.accuracyM,
    required this.speedMps,
    required this.isMocked,
    required this.timestamp,
  });

  final double lat;
  final double lng;
  final double accuracyM;

  /// iOS trả -1 khi chưa có tốc độ hợp lệ; giữ nguyên để log phản ánh đúng thiết bị.
  final double speedMps;
  final bool isMocked;
  final DateTime timestamp;
}

/// Đưa giờ mẫu gia tốc về giờ thật (cùng mốc với giờ GPS).
///
/// sensors_plus trên iOS đổi giờ cảm biến (tính từ lúc bật máy, không đếm lúc máy ngủ) sang giờ thật
/// bằng một độ lệch tính MỘT lần, nên mẫu gia tốc trễ dần so với GPS: đo thực địa 30/11 trễ 3–5 phút.
/// Khi đó cửa sổ không có điểm GPS (ERR_203, "Đang tìm tín hiệu vệ tinh"), tốc độ GPS cũ ghép với dáng
/// chạy mới (ERR_202 nhầm) và Đường chạy mất đoạn cuối.
///
/// Độ lệch = giờ nhận trừ giờ cảm biến, lấy nhỏ nhất trong các mẫu nhận được [window] gần nhất: bỏ được độ trễ khi mẫu
/// về dồn cục, mà vẫn bám theo khi độ lệch tăng vì máy ngủ. Giữ nguyên khoảng cách giữa các mẫu.
class SensorClock {
  SensorClock({this.window = const Duration(seconds: 1)});

  final Duration window;
  final _recent = ListQueue<(DateTime, Duration)>();

  DateTime toWallClock(DateTime sensor, DateTime now) {
    _recent.addLast((now, now.difference(sensor)));
    while (now.difference(_recent.first.$1) > window) {
      _recent.removeFirst();
    }
    final offset = _recent.map((e) => e.$2).reduce((a, b) => a < b ? a : b);
    return sensor.add(offset);
  }
}

/// Luồng cảm biến thô (không lọc, không gom cửa sổ). Dùng cho màn Ghi log (issue #8)
/// và là nền cho nguồn cảm biến thật của Module 3.
abstract class RawSensorStreams {
  Stream<AccelReading> accelerometer();
  Stream<GpsReading> gps();

  /// Xin quyền vị trí; trả thông báo lỗi (tiếng Việt) nếu không dùng được GPS, null nếu ổn.
  Future<String?> ensureLocationPermission();
}

/// Cấu hình GPS theo nền tảng, ~1 lần/giây, độ chính xác cao nhất.
/// - Android: chạy foreground service kèm thông báo cố định; không có thì khi tắt màn hình Android
///   ngừng GPS, ngừng gia tốc kế (Android 9+) và có thể dừng app giữa Phiên chạy.
/// - iOS: `UIBackgroundModes: location` trong Info.plist đã giữ app chạy ở nền.
LocationSettings gpsLocationSettings(TargetPlatform platform) => platform == TargetPlatform.android
    ? AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'SISO đang ghi Phiên chạy',
          notificationText: 'Đang dùng GPS để tính quãng đường, kể cả khi tắt màn hình.',
          notificationChannelName: 'Phiên chạy',
          // App chỉ có drawable/ic_launcher; mặc định của geolocator là mipmap (không có) nên phải chỉ rõ.
          notificationIcon: AndroidResource(name: 'ic_launcher', defType: 'drawable'),
          setOngoing: true,
          enableWakeLock: true,
        ),
      )
    : AppleSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        activityType: ActivityType.fitness,
        distanceFilter: 0,
        pauseLocationUpdatesAutomatically: false,
      );

/// Cảm biến thật của thiết bị: `sensors_plus` 50 Hz + `geolocator` (độ chính xác cao nhất).
class DeviceSensorStreams implements RawSensorStreams {
  const DeviceSensorStreams({this.accelPeriod = const Duration(milliseconds: 20)});

  /// 20 ms = 50 Hz.
  final Duration accelPeriod;

  @override
  Stream<AccelReading> accelerometer() {
    final clock = SensorClock(); // mỗi lần nghe một đồng hồ riêng
    return accelerometerEventStream(samplingPeriod: accelPeriod).map(
      (e) => AccelReading(x: e.x, y: e.y, z: e.z, timestamp: clock.toWallClock(e.timestamp, DateTime.now())),
    );
  }

  @override
  Stream<GpsReading> gps() => Geolocator.getPositionStream(
        locationSettings: gpsLocationSettings(defaultTargetPlatform),
      ).map(
        (p) => GpsReading(
          lat: p.latitude,
          lng: p.longitude,
          accuracyM: p.accuracy,
          speedMps: p.speed,
          isMocked: p.isMocked,
          timestamp: p.timestamp,
        ),
      );

  @override
  Future<String?> ensureLocationPermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return 'Định vị (Location Services) đang tắt. Bật trong Cài đặt rồi thử lại.';
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      return 'SISO chưa được cấp quyền vị trí. Vào Cài đặt > SISO > Vị trí để cấp quyền.';
    }
    return null;
  }
}
