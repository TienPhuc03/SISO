import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siso_project/src/core/network/university_events.dart';
import 'package:siso_project/src/features/auth/providers/auth_provider.dart';
import 'package:siso_project/src/features/inbox/data/inbox_repository.dart';
import 'package:siso_project/src/features/inbox/domain/turf_notice.dart';
import 'package:siso_project/src/features/inbox/presentation/inbox_screen.dart';
import 'package:siso_project/src/features/inbox/providers/inbox_providers.dart';
import 'package:siso_project/src/features/map/domain/hex_cell.dart';
import 'package:siso_project/src/features/tracking/domain/claim_zone.dart';

import 'auth_flow_test.dart' show FakeAuthRepository, student;

HexCell _hex(String id, String? arenaId) =>
    HexCell(h3Index: id, universityId: null, color: const Color(0xFFFFFFFF), shieldHp: 100, boundary: const [], arenaId: arenaId);

class FakeInboxRepository extends InboxRepository {
  FakeInboxRepository(this.inbox);

  Inbox inbox;
  int fetchCalls = 0;
  int markReadCalls = 0;

  @override
  Future<Inbox> fetch() async {
    fetchCalls++;
    return inbox;
  }

  @override
  Future<void> markRead() async {
    markReadCalls++;
    inbox = Inbox(items: [
      for (final n in inbox.items)
        TurfNotice(id: n.id, kind: n.kind, title: n.title, body: n.body, createdAt: n.createdAt, unread: false),
    ]);
  }
}

Map<String, dynamic> _body(int unread, List<Map<String, dynamic>> items) => {
      'success': true,
      'data': {'unreadCount': unread, 'items': items},
    };

Map<String, dynamic> _item(String id, String kind, {bool unread = true}) => {
      'id': id,
      'kind': kind,
      'title': 'Tiêu đề $id',
      'body': 'Nội dung $id',
      'createdAt': '2026-12-02T10:00:00.000Z',
      'unread': unread,
    };

void main() {
  group('Chạy chiếm đất chỉ khi đứng trong Đấu trường của Cụm mình', () {
    final hexes = {'in-north': _hex('in-north', 'arena-north'), 'in-south': _hex('in-south', 'arena-south'), 'free': _hex('free', null)};
    const clusters = {'arena-north': 'NORTH', 'arena-south': 'SOUTH'};

    test('ô thuộc Đấu trường cùng Cụm: được', () {
      expect(canClaimAt('in-north', hexes, clusters, 'NORTH'), isTrue);
    });

    test('Đấu trường Cụm khác, ô ngoài Đấu trường, ô không có trên bản đồ, chưa có Cụm: không', () {
      expect(canClaimAt('in-south', hexes, clusters, 'NORTH'), isFalse);
      expect(canClaimAt('free', hexes, clusters, 'NORTH'), isFalse);
      expect(canClaimAt('unknown', hexes, clusters, 'NORTH'), isFalse);
      expect(canClaimAt('in-north', hexes, clusters, null), isFalse);
    });

    test('đọc Cụm Đấu trường từ /turf/arenas, bỏ dòng thiếu id hoặc Cụm', () {
      expect(
        arenaClustersFrom([
          {'id': 'a1', 'clusterCode': 'NORTH'},
          {'id': 'a2', 'clusterCode': null},
          {'clusterCode': 'SOUTH'},
        ]),
        {'a1': 'NORTH'},
      );
    });
  });

  group('Hộp thư Ô đất', () {
    test('đọc dữ liệu API; loại lạ vẫn đọc được; sai định dạng thì rỗng', () {
      final inbox = Inbox.fromBody(_body(2, [_item('n1', 'SIEGED'), _item('n2', 'LOST'), _item('n3', 'XYZ', unread: false)]));
      expect(inbox.unreadCount, 2);
      expect(inbox.items.map((n) => n.kind), [TurfNoticeKind.sieged, TurfNoticeKind.lost, TurfNoticeKind.other]);
      expect(inbox.items.last.unread, isFalse);
      expect(Inbox.fromBody({'success': false}).items, isEmpty);
      expect(Inbox.fromBody('rác').unreadCount, 0);
    });

    late StreamController<String> events;
    setUp(() => events = StreamController<String>.broadcast());
    tearDown(() => events.close());

    Future<FakeInboxRepository> pump(WidgetTester tester, Inbox inbox, Widget home) async {
      final repo = FakeInboxRepository(inbox);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(FakeAuthRepository()..restoredUser = student),
          inboxRepositoryProvider.overrideWithValue(repo),
          turfNotificationEventProvider.overrideWith((ref) => events.stream),
        ],
        child: MaterialApp(home: Scaffold(body: home)),
      ));
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('badge hiện số chưa đọc; có thông báo mới cho Trường mình thì tự cập nhật, Trường khác thì không',
        (tester) async {
      final repo = await pump(tester, Inbox.fromBody(_body(1, [_item('n1', 'SIEGED')])), const InboxButton());
      expect(find.text('1'), findsOneWidget);

      repo.inbox = Inbox.fromBody(_body(3, [_item('n1', 'SIEGED')]));
      events.add('uni-khac');
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget, reason: 'sự kiện của Trường khác: không tải lại');

      events.add(student.university!.id);
      await tester.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('mở Hộp thư: hiện các thông báo và đánh dấu đã đọc, badge về 0', (tester) async {
      final repo = await pump(
        tester,
        Inbox.fromBody(_body(2, [_item('n1', 'SIEGED'), _item('n2', 'LOST')])),
        const InboxButton(),
      );
      await tester.tap(find.byKey(const Key('inbox_button')));
      await tester.pumpAndSettle();

      expect(find.text('Tiêu đề n1'), findsOneWidget);
      expect(find.text('Nội dung n2'), findsOneWidget);
      expect(repo.markReadCalls, 1);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.widget<Badge>(find.byKey(const Key('inbox_badge'))).isLabelVisible, isFalse);
    });

    testWidgets('Hộp thư rỗng: không gọi đánh dấu đã đọc, hiện hướng dẫn', (tester) async {
      final repo = await pump(tester, const Inbox(), const InboxScreen());
      expect(find.byKey(const Key('inbox_empty')), findsOneWidget);
      expect(repo.markReadCalls, 0);
    });
  });
}
