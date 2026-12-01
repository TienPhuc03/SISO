import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Lấy vị trí hiện tại của người dùng để căn camera bản đồ.
abstract class UserLocationSource {
  /// Vị trí hiện tại, hoặc `null` khi tắt định vị, bị từ chối quyền, hết thời gian hay lỗi.
  /// [requestPermission] = false: chưa có quyền thì trả `null` ngay, không hiện hộp thoại xin quyền.
  /// Không bao giờ ném lỗi.
  Future<LatLng?> currentPosition({bool requestPermission = true});

  /// Vị trí gần nhất máy còn nhớ (trả ngay, có thể cũ), để căn camera tức thì khi mở bản đồ.
  /// `null` khi không có, chưa có quyền, trên web, hay lỗi. Không xin quyền, không bao giờ ném lỗi.
  Future<LatLng?> lastKnownPosition();

  /// Vị trí mới mỗi khi người dùng di chuyển. Chỉ gọi sau khi [currentPosition] đã trả vị trí
  /// (tức là đã có quyền). Lỗi bị bỏ qua, không bao giờ ném lỗi.
  /// geolocator dùng chung một luồng cho cả app: phải huỷ trước khi Phiên chạy mở luồng GPS chạy nền.
  Stream<LatLng> positionStream();
}

/// Bản dùng Geolocator (CoreLocation trên iOS). Xin quyền "khi dùng app" nếu chưa có.
class GeolocatorLocationSource implements UserLocationSource {
  const GeolocatorLocationSource({this.timeLimit = const Duration(seconds: 10)});

  final Duration timeLimit;

  @override
  Future<LatLng?> currentPosition({bool requestPermission = true}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever ||
          permission == LocationPermission.unableToDetermine) {
        return null;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: timeLimit,
      );
      return LatLng(position.latitude, position.longitude);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<LatLng?> lastKnownPosition() async {
    // Geolocator không hỗ trợ getLastKnownPosition trên web.
    if (kIsWeb) return null;
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always && permission != LocationPermission.whileInUse) {
        return null;
      }
      final position = await Geolocator.getLastKnownPosition();
      return position == null ? null : LatLng(position.latitude, position.longitude);
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<LatLng> positionStream() => Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5),
      )
          .map((p) => LatLng(p.latitude, p.longitude))
          .handleError((Object _) {});
}

final userLocationSourceProvider =
    Provider<UserLocationSource>((ref) => const GeolocatorLocationSource());
