import '../../map/domain/hex_cell.dart';

/// Ô [cell] (nơi Sinh viên đang đứng) có thuộc một Đấu trường của Cụm [myCluster] không.
/// Chỉ khi đó mới hiện nút "Chạy chiếm đất"; server vẫn tự chặn Cụm khác (ERR_306).
bool canClaimAt(String cell, Map<String, HexCell> hexes, Map<String, String> arenaClusters, String? myCluster) {
  final arenaId = hexes[cell]?.arenaId;
  return myCluster != null && arenaId != null && arenaClusters[arenaId] == myCluster;
}

/// `id -> clusterCode` từ `GET /turf/arenas`; bỏ Đấu trường thiếu id hoặc Cụm.
Map<String, String> arenaClustersFrom(List<Map<String, dynamic>> arenas) => {
      for (final a in arenas)
        if (a['id'] case final String id)
          if (a['clusterCode'] case final String cluster) id: cluster,
    };
