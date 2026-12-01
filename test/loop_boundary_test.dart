import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siso_project/src/features/map/domain/hex_cell.dart';
import 'package:siso_project/src/features/tracking/domain/loop_boundary.dart';
import 'package:siso_project/src/features/tracking/providers/tracking_session_notifier.dart';

/// Lưới giả: ô là số nguyên, hai ô liền kề khi hơn kém nhau 1, cộng các cặp khai báo thêm.
bool Function(String, String) _grid(Set<(String, String)> extra) =>
    (a, b) => (int.parse(a) - int.parse(b)).abs() == 1 || extra.contains((a, b)) || extra.contains((b, a));

void main() {
  test('quay về đúng ô đầu: vòng là các ô đã đi qua, không lặp ô đầu', () {
    expect(findLoop(['1', '2', '3', '4', '5', '1'], _grid({})), ['1', '2', '3', '4', '5']);
  });

  test('ô cuối liền kề ô đầu cũng là khép', () {
    expect(findLoop(['1', '2', '3', '4', '5', '9'], _grid({('1', '9')})), ['1', '2', '3', '4', '5', '9']);
  });

  test('bỏ đoạn khởi động trước vòng và đoạn chạy thêm sau vòng', () {
    final cells = ['20', '30', '1', '2', '3', '4', '5', '1', '40', '50'];
    expect(findLoop(cells, _grid({})), ['1', '2', '3', '4', '5']);
  });

  test('đứng lâu trong một ô (ô trùng liên tiếp) không làm hỏng vòng', () {
    expect(findLoop(['1', '1', '2', '3', '3', '3', '4', '1'], _grid({})), ['1', '2', '3', '4']);
  });

  test('chạy thẳng không về lại: không có vòng', () {
    expect(findLoop(['1', '3', '5', '7', '9'], _grid({})), isNull);
  });

  test('3 ô quanh một đỉnh lục giác chưa tính là vòng', () {
    expect(findLoop(['1', '2', '3', '1'], _grid({})), isNull);
  });

  test('chạy đi rồi quay về đường cũ (đi lại ô cũ) không phải vòng', () {
    expect(findLoop(['1', '3', '5', '7', '5', '3', '1'], _grid({})), isNull);
  });

  test('Đấu trường: chọn Đấu trường chứa nhiều ô biên nhất, bỏ ô không thuộc Đấu trường', () {
    HexCell cell(String id, String? arena) => HexCell(
          h3Index: id,
          universityId: null,
          color: const Color(0xFF000000),
          shieldHp: 100,
          boundary: const [],
          arenaId: arena,
        );
    final hexes = {
      'a': cell('a', 'sala'),
      'b': cell('b', 'sala'),
      'c': cell('c', 'other'),
      'd': cell('d', null),
    };
    expect(arenaOfCells(hexes, ['a', 'b', 'c', 'd', 'x']), 'sala');
    expect(arenaOfCells(hexes, ['d', 'x']), isNull);
  });
}
