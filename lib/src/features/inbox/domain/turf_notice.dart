/// Loại thông báo Ô đất (khớp `TurfNoticeKind` ở backend `notifications/turf-inbox.ts`).
enum TurfNoticeKind { sieged, lost, expiring, other }

TurfNoticeKind _kindOf(Object? raw) => switch (raw) {
      'SIEGED' => TurfNoticeKind.sieged,
      'LOST' => TurfNoticeKind.lost,
      'EXPIRING' => TurfNoticeKind.expiring,
      _ => TurfNoticeKind.other,
    };

/// Một thông báo trong Hộp thư Ô đất của Trường.
class TurfNotice {
  const TurfNotice({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.unread,
  });

  factory TurfNotice.fromJson(Map<String, dynamic> json) => TurfNotice(
        id: json['id'] as String? ?? '',
        kind: _kindOf(json['kind']),
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '')?.toLocal() ?? DateTime.now(),
        unread: json['unread'] == true,
      );

  final String id;
  final TurfNoticeKind kind;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool unread;
}

class Inbox {
  const Inbox({this.unreadCount = 0, this.items = const []});

  /// Đọc `data` của `GET /notifications`; sai định dạng thì Hộp thư rỗng.
  factory Inbox.fromBody(Object? body) {
    final data = body is Map && body['success'] == true ? body['data'] : null;
    if (data is! Map) return const Inbox();
    final items = data['items'];
    return Inbox(
      unreadCount: (data['unreadCount'] as num?)?.toInt() ?? 0,
      items: [
        if (items is List)
          for (final item in items)
            if (item is Map) TurfNotice.fromJson(Map<String, dynamic>.from(item)),
      ],
    );
  }

  final int unreadCount;
  final List<TurfNotice> items;
}
