import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../../core/errors/siso_exceptions.dart';
import '../../../core/network/api_client.dart';
import '../domain/telemetry_window.dart';

/// Gửi từng cửa sổ cảm biến lên server để kiểm định (Cổng Động học + Cổng Sinh trắc).
class TelemetryRepository {
  /// Ném [SisoException] khi server từ chối (ERR_2xx, HTTP_401...); lỗi mạng ném nguyên [DioException].
  ///
  /// Có [signingKey] thì ký nguyên văn body đã mã hoá, nên phải gửi đúng chuỗi JSON này.
  Future<VerifyWindowResult> verifyWindow(
    TelemetryWindow window, {
    String? sessionId,
    String? signingKey,
    int? seq,
  }) async {
    final body = jsonEncode(window.toJson(sessionId: sessionId, seq: seq));
    try {
      final response = await ApiClient.dio.post(
        '/api/v1/telemetry/verify',
        data: body,
        options: Options(
          headers: {if (signingKey != null) 'X-Siso-Signature': signTelemetryBody(signingKey, body)},
        ),
      );
      return parseVerifyResult(response.data);
    } on DioException catch (e) {
      final error = parseErrorBody(e.response?.data);
      if (error != null) throw error;
      rethrow;
    }
  }

  /// Kết thúc Phiên chạy không khép vòng; trả số km server vừa cộng. Lỗi ném như [verifyWindow].
  Future<double> finishSession(String sessionId) async {
    try {
      final response = await ApiClient.dio.post('/api/v1/telemetry/finish', data: {'sessionId': sessionId});
      return ((response.data as Map)['data']['addedKm'] as num).toDouble();
    } on DioException catch (e) {
      final error = parseErrorBody(e.response?.data);
      if (error != null) throw error;
      rethrow;
    }
  }

  /// Khép vòng (thay cho [finishSession]): server cộng km và tác động lên các ô.
  /// Trả số ô Chiếm / Tuần tra / Công phá và km đã cộng. Lỗi ném như [verifyWindow].
  Future<LoopResult> claimLoop(
    String sessionId,
    List<String> boundary, {
    String? arenaId,
  }) async {
    try {
      final response = await ApiClient.dio.post('/api/v1/turf/claim-loop', data: {
        'sessionId': sessionId,
        'boundaryH3Indexes': boundary,
        if (arenaId != null) 'arenaId': arenaId,
      });
      final data = (response.data as Map)['data'] as Map;
      int count(String key) => (data[key] as num?)?.toInt() ?? 0;
      return (
        claimedCount: count('claimedCount'),
        patrolledCount: count('patrolledCount'),
        siegedCount: count('siegedCount'),
        addedKm: (data['addedKm'] as num).toDouble(),
      );
    } on DioException catch (e) {
      final error = parseErrorBody(e.response?.data);
      if (error != null) throw error;
      rethrow;
    }
  }
}

/// Kết quả một Vòng khép: Chiếm (Ô Trung lập hoặc Công phá về 0), Tuần tra (Ô của mình), Công phá (-25 Độ bền).
typedef LoopResult = ({int claimedCount, int patrolledCount, int siegedCount, double addedKm});

/// "Chiếm 2 ô · Tuần tra 3 ô · Công phá 1 ô", chỉ nêu tác động có xảy ra; rỗng nếu không có ô nào.
String loopSummaryText(int claimed, int patrolled, int sieged) => [
      if (claimed > 0) 'Chiếm $claimed ô',
      if (patrolled > 0) 'Tuần tra $patrolled ô',
      if (sieged > 0) 'Công phá $sieged ô (-25 Độ bền)',
    ].join(' · ');

/// HMAC-SHA256 (hex) của body. Phải khớp `signBody` ở `backend/.../telemetry-signature.ts`.
String signTelemetryBody(String signingKey, String body) =>
    Hmac(sha256, utf8.encode(signingKey)).convert(utf8.encode(body)).toString();

/// Đọc `data` của BaseResponseDto trả về từ `verify`.
VerifyWindowResult parseVerifyResult(Object? body) {
  if (body is! Map || body['success'] != true || body['data'] is! Map) {
    throw const FormatException('Phản hồi verify không đúng định dạng BaseResponseDto.');
  }
  final data = body['data'] as Map;
  return VerifyWindowResult(
    sessionId: data['sessionId'] as String,
    signingKey: data['signingKey'] as String?,
    windowPassed: data['windowPassed'] == true,
    consecutiveFailures: (data['consecutiveFailures'] as num?)?.toInt() ?? 0,
    biometricApplied: data['biometricApplied'] == true,
    cadenceSpm: (data['cadenceSpm'] as num?)?.toInt() ?? 0,
    message: data['message'] as String? ?? '',
  );
}

/// Đọc body lỗi của AllExceptionsFilter: `{ success: false, code, message }`. Không phải dạng đó thì trả null.
SisoException? parseErrorBody(Object? body) {
  if (body is! Map || body['success'] != false || body['code'] is! String) return null;
  final message = body['message'];
  return SisoException(
    code: body['code'] as String,
    message: message is List ? message.join('; ') : '${message ?? ''}',
  );
}
