import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'socket_manager.dart';

/// Sự kiện socket chỉ mang `{ universityId }` (server không gửi tên người dùng qua socket vì socket không cần
/// đăng nhập): phát id Trường, app tự tải lại dữ liệu qua REST có JWT. Chỉ nghe socket khi có người nghe stream.
Stream<String> universityEvents(String event) {
  late final StreamController<String> controller;
  void handler(dynamic data) {
    if (data is Map && data['universityId'] is String) controller.add(data['universityId'] as String);
  }

  controller = StreamController<String>.broadcast(
    onListen: () => SocketManager.on(event, handler),
    onCancel: () => SocketManager.off(event, handler),
  );
  return controller.stream;
}

/// Km của một Trường vừa đổi (kết thúc Phiên chạy, Vòng khép): tải lại bảng xếp hạng, top người chạy.
final leaderboardChangedProvider =
    StreamProvider.autoDispose<String>((ref) => universityEvents('leaderboard_changed'));

/// Hộp thư Ô đất của một Trường có thông báo mới.
final turfNotificationEventProvider =
    StreamProvider.autoDispose<String>((ref) => universityEvents('turf_notification'));
