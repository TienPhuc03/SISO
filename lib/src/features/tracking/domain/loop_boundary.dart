/// Vòng khép nhỏ nhất được tính (số ô biên). 3 ô quanh một đỉnh lục giác có thể chỉ là chạy thẳng
/// dọc ranh giới ô, nên phải từ 4 ô trở lên mới là chạy vòng thật.
const minLoopCells = 4;

/// Tìm Vòng khép dài nhất trong chuỗi ô H3 theo thứ tự chạy qua: đoạn không đi lại ô cũ mà ô cuối
/// trùng hoặc liền kề ô đầu. Hình gì cũng được; chạy khởi động trước hay chạy thêm sau vòng đều bỏ qua.
/// Trả ô biên theo thứ tự (đúng dạng `boundaryH3Indexes` của claim-loop), null nếu chưa có vòng nào.
/// Server vẫn kiểm lại (tự cắt, ngoài Đấu trường, lệch vệt GPS, > 150 ô).
List<String>? findLoop(List<String> cells, bool Function(String a, String b) areNeighbors) {
  final seq = <String>[];
  for (final c in cells) {
    if (seq.isEmpty || seq.last != c) seq.add(c);
  }

  List<String>? best;
  void consider(List<String> ring) {
    if (ring.length >= minLoopCells && ring.length > (best?.length ?? 0)) best = ring;
  }

  for (var i = 0; i < seq.length; i++) {
    final seen = {seq[i]};
    for (var k = i + 1; k < seq.length; k++) {
      final c = seq[k];
      if (c == seq[i]) {
        consider(seq.sublist(i, k)); // về lại đúng ô đầu
        break;
      }
      if (!seen.add(c)) break; // đi lại ô cũ: từ đây không còn là vòng đơn
      if (areNeighbors(seq[i], c)) consider(seq.sublist(i, k + 1));
    }
  }
  return best;
}
