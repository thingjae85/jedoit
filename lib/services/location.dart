import 'package:geolocator/geolocator.dart';

/// 지금 위치 한 번. 좌표는 서버에 거리 판정용으로만 보낸다.
class GeoFix {
  const GeoFix({required this.lat, required this.lng, this.accuracy});
  final double lat;
  final double lng;

  /// 오차 반경(m)
  final double? accuracy;
}

class LocationException implements Exception {
  LocationException(this.message);
  final String message;
  @override
  String toString() => message;
}

typedef Locator = Future<GeoFix> Function();

/// 위치 권한을 묻고 지금 위치를 한 번 읽는다.
Future<GeoFix> currentFix() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw LocationException('휴대폰의 위치 서비스를 켜 주세요.');
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
    throw LocationException('위치 권한을 허용해야 장소 인증을 할 수 있어요. 설정에서 저두잇의 위치 권한을 켜 주세요.');
  }
  try {
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
    );
    return GeoFix(lat: p.latitude, lng: p.longitude, accuracy: p.accuracy);
  } catch (_) {
    throw LocationException('위치를 찾지 못했어요. 밖이나 창가에서 다시 시도해 주세요.');
  }
}

/// 거리를 읽기 쉽게: 85m, 1.2km
String distanceLabel(int meters) =>
    meters < 1000 ? '${meters}m' : '${(meters / 1000).toStringAsFixed(meters < 10000 ? 1 : 0)}km';

/// 산책 중 위치를 계속 받는다. 권한이 없거나 위치를 못 쓰면 [LocationException]을 낸다.
/// 받은 좌표는 거리 계산에만 쓰고 저장하지 않는다.
typedef PositionWatcher = Stream<GeoFix> Function();

Stream<GeoFix> watchDevicePosition() async* {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw LocationException('휴대폰의 위치 서비스가 꺼져 있어요.');
  }
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
    throw LocationException('위치 권한이 없어 거리를 잴 수 없어요.');
  }
  yield* Geolocator.getPositionStream(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 3),
  ).map((p) => GeoFix(lat: p.latitude, lng: p.longitude, accuracy: p.accuracy));
}
