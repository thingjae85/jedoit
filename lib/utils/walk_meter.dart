import 'dart:math' as math;

import '../services/location.dart';

/// 산책 거리를 위치 점들로 더한다. 경로는 남기지 않고 마지막 점과 합계만 쥔다.
///
/// GPS 오차를 줄이려고:
/// - 오차 반경이 [maxAccuracy]m보다 큰 점은 버린다.
/// - 오차보다 작게 움직인 점은 제자리 흔들림으로 보고 더하지 않는다.
/// - 사람이 걸을 수 없는 속도([maxSpeed] m/s)로 튄 점은 버린다.
class WalkMeter {
  WalkMeter({this.maxAccuracy = 40, this.maxSpeed = 7, double meters = 0}) : _meters = meters;

  final double maxAccuracy;
  final double maxSpeed;

  double _meters;
  GeoFix? _last;
  DateTime? _lastAt;

  /// 좋은 점을 하나라도 받았는지.
  bool get hasFix => _last != null;

  double get meters => _meters;

  /// 버린 점 수 (화면에 '신호가 약해요'를 띄울 때).
  int rejected = 0;

  /// 점 하나를 더한다. 더한 거리(m)를 돌려준다.
  double add(GeoFix fix, DateTime at) {
    final acc = fix.accuracy ?? 0;
    if (acc > maxAccuracy) {
      rejected++;
      return 0;
    }
    final last = _last;
    final lastAt = _lastAt;
    if (last == null || lastAt == null) {
      _last = fix;
      _lastAt = at;
      return 0;
    }
    final d = distanceMeters(last.lat, last.lng, fix.lat, fix.lng);
    final jitter = math.max(3.0, math.max(acc, last.accuracy ?? 0) * 0.5);
    if (d < jitter) return 0;
    final secs = at.difference(lastAt).inMilliseconds / 1000;
    if (secs <= 0 || d / secs > maxSpeed) {
      rejected++;
      // 튄 점은 버리되, 너무 오래 멈춰 있지 않게 시간만 앞으로 당긴다.
      _lastAt = at;
      return 0;
    }
    _meters += d;
    _last = fix;
    _lastAt = at;
    return d;
  }

  /// 일시 정지 뒤 이어 걸을 때: 멈춘 사이 이동한 거리는 더하지 않는다.
  void resetAnchor() {
    _last = null;
    _lastAt = null;
  }
}

/// 두 좌표 사이 거리(m), 하버사인 공식.
double distanceMeters(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}
