import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/university_events.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/inbox_repository.dart';
import '../domain/turf_notice.dart';

final inboxRepositoryProvider = Provider<InboxRepository>((ref) => InboxRepository());

/// Hộp thư của Trường mình. Có `turf_notification` cho đúng Trường mình thì tự tải lại (badge cập nhật ngay).
/// Chưa chọn Trường / admin: Hộp thư rỗng, không gọi API.
final inboxProvider = FutureProvider<Inbox>((ref) async {
  final session = ref.watch(authSessionProvider);
  final universityId = session is AuthSignedIn ? session.user.university?.id : null;
  if (universityId == null) return const Inbox();
  ref.listen(turfNotificationEventProvider, (_, next) {
    if (next.valueOrNull == universityId) ref.invalidateSelf();
  });
  return ref.watch(inboxRepositoryProvider).fetch();
});
