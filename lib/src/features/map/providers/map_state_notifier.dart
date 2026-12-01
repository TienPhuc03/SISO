import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:latlong2/latlong.dart';

import '../../../core/constants/colors.dart';
import '../data/hexagon_repository.dart';
import '../domain/h3_boundary.dart';
import '../domain/hex_cell.dart';

/// Quản lý trạng thái các ô lục giác H3 trên bản đồ (h3Index → HexCell).
///
/// Tải toàn bộ ô một lần, giữ sẵn ranh giới; sự kiện `hex_claimed` chỉ đổi chủ và màu
/// của các ô đã tải (quyết định ở ticket wayfinder #6).
class MapStateNotifier extends StateNotifier<Map<String, HexCell>> {
  MapStateNotifier({
    required HexagonRepository repository,
    required HexBoundariesFn boundariesOf,
    SyntheticCellsFn syntheticCells = syntheticCellsAround,
  })  : _repository = repository,
        _boundariesOf = boundariesOf,
        _syntheticCells = syntheticCells,
        super(const {});

  final HexagonRepository _repository;
  final HexBoundariesFn _boundariesOf;
  final SyntheticCellsFn _syntheticCells;

  /// Các ô giả đang hiển thị (chỉ có khi bật chế độ đo hiệu năng).
  final Set<String> _syntheticIds = {};

  final StreamController<Set<String>> _claimedCells = StreamController.broadcast();

  /// Các ô vừa đổi chủ theo `hex_claimed`, để lớp hiệu ứng Pulse biết cần nháy ô nào.
  Stream<Set<String>> get claimedCells => _claimedCells.stream;
  int get syntheticCount => _syntheticIds.length;

  /// Tải toàn bộ ô từ backend (tất cả Đấu trường đang có, chưa lọc).
  /// Ranh giới của cả lô được tính một lượt trong Isolate phụ; ô có `h3Index` không hợp lệ bị bỏ.
  Future<void> loadHexagons() async {
    final rows = await _repository.fetchArenaHexagons();
    if (!mounted) return;

    final validRows = [
      for (final row in rows)
        if (row['h3Index'] case final String h3Index when h3Index.isNotEmpty) (h3Index, row),
    ];
    final boundaries = await _boundariesOf([for (final (h3Index, _) in validRows) h3Index]);
    if (!mounted) return;

    final cells = <String, HexCell>{};
    for (final (h3Index, row) in validRows) {
      final boundary = boundaries[h3Index];
      if (boundary == null || boundary.isEmpty) continue;
      cells[h3Index] = HexCell(
        h3Index: h3Index,
        universityId: row['ownerUniversityId'] as String?,
        color: parseHexColor(row['hexColor']),
        shieldHp: (row['shieldHp'] as num?)?.toInt() ?? 100,
        boundary: boundary,
        arenaId: row['arenaId'] as String?,
      );
    }
    // Giữ các ô đã thêm trước đó (vd. ô giả của bảng đo hiệu năng) nếu tải xong muộn hơn.
    state = {...state, ...cells};
  }

  /// Chế độ đo hiệu năng: thêm ô giả quanh [center] cho tới khi bản đồ có đủ [targetTotal] ô.
  /// Ô giả trùng ô thật bị bỏ qua (ô thật giữ nguyên). Chỉ nằm trong bộ nhớ, không gửi backend.
  Future<void> addSyntheticCells({required LatLng center, int targetTotal = 500}) async {
    removeSyntheticCells();
    final missing = targetTotal - state.length;
    if (missing <= 0) return;

    // Xin dư để bù các ô trùng với ô thật.
    final generated = await _syntheticCells(center, missing + state.length);
    if (!mounted) return;

    final next = Map<String, HexCell>.of(state);
    for (final MapEntry(key: h3Index, value: boundary) in generated.entries) {
      if (next.length >= targetTotal) break;
      if (next.containsKey(h3Index) || boundary.isEmpty) continue;
      next[h3Index] = HexCell(
        h3Index: h3Index,
        universityId: null,
        color: CampusColors.neutralHex,
        shieldHp: 100,
        boundary: boundary,
      );
      _syntheticIds.add(h3Index);
    }
    state = next;
  }

  /// Gỡ toàn bộ ô giả, trả bản đồ về dữ liệu thật.
  void removeSyntheticCells() {
    if (_syntheticIds.isEmpty || !mounted) return;
    state = {
      for (final entry in state.entries)
        if (!_syntheticIds.contains(entry.key)) entry.key: entry.value,
    };
    _syntheticIds.clear();
  }

  /// Áp sự kiện `hex_claimed` từ WebSocket:
  /// `{ universityId, universityCode, hexColor, claimedHexes, siegedHexes, arenaId, claimedAt }`.
  /// - `claimedHexes`: Ô vừa Chiếm hoặc Tuần tra, về Trường này với Độ bền 100.
  /// - `siegedHexes`: `[{ h3Index, shieldHp }]` Ô bị Công phá, giữ chủ cũ, chỉ giảm Độ bền.
  /// Ô chưa có trên bản đồ bị bỏ qua; payload sai định dạng bị bỏ qua.
  void applyHexClaimed(dynamic event) {
    if (!mounted || event is! Map) return;
    final universityId = event['universityId'];
    final claimedHexes = event['claimedHexes'];
    if (universityId is! String || claimedHexes is! List) return;

    final color = parseHexColor(event['hexColor']);
    final next = Map<String, HexCell>.of(state);
    final changed = <String>{};
    for (final h3Index in claimedHexes) {
      if (h3Index is! String) continue;
      final cell = next[h3Index];
      if (cell == null) continue;
      // Server đặt shield_hp = 100 khi Chiếm / Tuần tra (TurfService.claimLoop).
      next[h3Index] = cell.copyWith(universityId: universityId, color: color, shieldHp: 100);
      changed.add(h3Index);
    }
    var sieged = false;
    if (event['siegedHexes'] case final List hexes) {
      for (final hex in hexes) {
        if (hex is! Map || hex['h3Index'] is! String || hex['shieldHp'] is! num) continue;
        final cell = next[hex['h3Index']];
        if (cell == null) continue;
        next[cell.h3Index] = cell.copyWith(shieldHp: (hex['shieldHp'] as num).toInt());
        sieged = true;
      }
    }
    if (changed.isEmpty && !sieged) return;
    state = next;
    // Chỉ nháy Ô đổi chủ / hồi Độ bền; Ô bị Công phá chỉ mờ đi theo Độ bền.
    if (changed.isNotEmpty) _claimedCells.add(changed);
  }

  /// Giữ một tham chiếu cố định để gỡ đúng listener này khỏi socket khi dispose.
  late final void Function(dynamic event) _onHexClaimed = applyHexClaimed;

  /// Lắng nghe `hex_claimed` qua socket đã khởi tạo trong `main`.
  /// Kết nối lại được: tải lại toàn bộ ô. Bù các `hex_claimed` đã lỡ lúc mất kết nối, và lần tải
  /// đầu bị lỗi (mở app khi mất mạng / server chưa chạy) thì bản đồ không trống mãi.
  void _onConnected(dynamic _) => loadHexagons();

  void subscribeRealtime() {
    _repository.subscribeHexClaimed(_onHexClaimed);
    _repository.subscribeConnected(_onConnected);
  }

  @override
  void dispose() {
    // Socket sống suốt app: không gỡ thì mỗi lần provider tạo lại sẽ để lại một listener chết.
    _repository.unsubscribeHexClaimed(_onHexClaimed);
    _repository.unsubscribeConnected(_onConnected);
    _claimedCells.close();
    super.dispose();
  }
}

final hexagonRepositoryProvider = Provider<HexagonRepository>((ref) => HexagonRepository());

final mapStateNotifierProvider =
    StateNotifierProvider<MapStateNotifier, Map<String, HexCell>>((ref) {
  final notifier = MapStateNotifier(
    repository: ref.watch(hexagonRepositoryProvider),
    boundariesOf: h3BoundariesInIsolate,
  );
  notifier.loadHexagons();
  notifier.subscribeRealtime();
  return notifier;
});
