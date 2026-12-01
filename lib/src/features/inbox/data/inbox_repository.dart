import '../../../core/network/api_client.dart';
import '../domain/turf_notice.dart';

/// Hộp thư Ô đất của Trường người dùng (`/api/v1/notifications`, cần đăng nhập).
class InboxRepository {
  Future<Inbox> fetch() async => Inbox.fromBody((await ApiClient.dio.get('/api/v1/notifications')).data);

  /// Đánh dấu đã đọc hết (mốc riêng từng người).
  Future<void> markRead() => ApiClient.dio.post('/api/v1/notifications/read');
}
