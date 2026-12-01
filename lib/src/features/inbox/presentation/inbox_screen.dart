import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/siso_theme.dart';
import '../domain/turf_notice.dart';
import '../providers/inbox_providers.dart';

/// Nút chuông trên Bản đồ, kèm số thông báo chưa đọc.
class InboxButton extends ConsumerWidget {
  const InboxButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(inboxProvider).valueOrNull?.unreadCount ?? 0;
    return Badge(
      key: const Key('inbox_badge'),
      isLabelVisible: unread > 0,
      label: Text(unread > 99 ? '99+' : '$unread'),
      child: SisoCircleButton(
        key: const Key('inbox_button'),
        size: 32,
        background: SisoColors.bg,
        tooltip: 'Hộp thư Ô đất',
        icon: unread > 0 ? Icons.notifications_active_outlined : Icons.notifications_none,
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const InboxScreen())),
      ),
    );
  }
}

/// Hộp thư Ô đất: bị Công phá, bị Chiếm mất, sắp về Trung lập. Mở màn là đánh dấu đã đọc.
class InboxScreen extends ConsumerStatefulWidget {
  const InboxScreen({super.key});

  @override
  ConsumerState<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends ConsumerState<InboxScreen> {
  @override
  void initState() {
    super.initState();
    _markRead();
  }

  /// Đánh dấu đã đọc rồi tải lại để badge trên Bản đồ về 0.
  Future<void> _markRead() async {
    final before = await ref.read(inboxProvider.future).catchError((_) => const Inbox());
    if (before.unreadCount == 0) return;
    try {
      await ref.read(inboxRepositoryProvider).markRead();
      if (mounted) ref.invalidate(inboxProvider);
    } catch (_) {
      // Lỗi mạng: lần mở sau đánh dấu lại.
    }
  }

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(inboxProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Hộp thư Ô đất')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(inboxProvider);
          await ref.read(inboxProvider.future).catchError((_) => const Inbox());
        },
        child: inbox.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => ListView(
            children: [
              const SizedBox(height: 80),
              const Center(child: Text('Không tải được Hộp thư.', key: Key('inbox_error'))),
              Center(
                child: TextButton(onPressed: () => ref.invalidate(inboxProvider), child: const Text('Thử lại')),
              ),
            ],
          ),
          data: (data) => data.items.isEmpty
              ? ListView(
                  children: const [
                    SizedBox(height: 80),
                    Center(
                      key: Key('inbox_empty'),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 32),
                        child: Text(
                          'Chưa có thông báo. Khi Ô đất của trường bạn bị Công phá, bị chiếm hoặc sắp về Trung lập, '
                          'thông báo sẽ hiện ở đây.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: SisoColors.body),
                        ),
                      ),
                    ),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: data.items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _NoticeTile(notice: data.items[i]),
                ),
        ),
      ),
    );
  }
}

class _NoticeTile extends StatelessWidget {
  const _NoticeTile({required this.notice});

  final TurfNotice notice;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (notice.kind) {
      TurfNoticeKind.lost => (Icons.flag_outlined, const Color(0xFFC62828)),
      TurfNoticeKind.sieged => (Icons.shield_outlined, const Color(0xFFE65100)),
      TurfNoticeKind.expiring => (Icons.timer_outlined, SisoColors.accent),
      TurfNoticeKind.other => (Icons.notifications_none, SisoColors.body),
    };
    String two(int v) => v.toString().padLeft(2, '0');
    final t = notice.createdAt;
    final when = '${two(t.hour)}:${two(t.minute)} · ${two(t.day)}/${two(t.month)}';
    return Container(
      key: Key('notice_${notice.id}'),
      padding: const EdgeInsets.all(14),
      decoration: sisoCard(radius: 16, border: notice.unread ? color.withValues(alpha: 0.5) : SisoColors.border),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(notice.title, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                    ),
                    if (notice.unread)
                      Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(notice.body, style: const TextStyle(fontSize: 13, height: 1.4, color: SisoColors.body)),
                const SizedBox(height: 6),
                Text(when, style: const TextStyle(fontSize: 11, color: SisoColors.caption)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
