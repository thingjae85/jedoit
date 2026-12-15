import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

/// 장소 검색 결과 하나.
class PlaceHit {
  const PlaceHit({required this.name, required this.address, required this.lat, required this.lng});

  /// 짧은 이름 (예: 서울대학교 중앙도서관)
  final String name;

  /// 전체 주소
  final String address;
  final double lat;
  final double lng;
}

class GeocodeException implements Exception {
  GeocodeException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 검색어로 장소를 찾는다. 테스트에서는 가짜를 넣는다.
typedef PlaceSearch = Future<List<PlaceHit>> Function(String query);

/// OpenStreetMap Nominatim(무료, 키 없음)으로 주소·장소 이름을 찾는다.
/// 이용 규칙에 맞게 검색 버튼을 눌렀을 때만 한 번 부르고, 자동 완성에는 쓰지 않는다.
Future<List<PlaceHit>> searchPlaces(String query, {http.Client? client}) async {
  final q = query.trim();
  if (q.isEmpty) return const [];
  final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
    'q': q,
    'format': 'jsonv2',
    'limit': '6',
    'accept-language': 'ko',
  });
  final c = client ?? http.Client();
  try {
    final res = await c
        .get(uri, headers: kIsWeb ? const {} : const {'User-Agent': 'jeoduit-app/0.1 (class project)'})
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) throw GeocodeException('검색이 잠시 안 돼요. 조금 뒤에 다시 해 주세요.');
    final rows = jsonDecode(utf8.decode(res.bodyBytes)) as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        if (double.tryParse('${r['lat']}') != null && double.tryParse('${r['lon']}') != null)
          PlaceHit(
            name: _shortName(r),
            address: '${r['display_name'] ?? ''}',
            lat: double.parse('${r['lat']}'),
            lng: double.parse('${r['lon']}'),
          ),
    ];
  } on GeocodeException {
    rethrow;
  } catch (_) {
    throw GeocodeException('검색하지 못했어요. 인터넷 연결을 확인해 주세요.');
  } finally {
    if (client == null) c.close();
  }
}

String _shortName(Map<String, dynamic> r) {
  final n = '${r['name'] ?? ''}'.trim();
  if (n.isNotEmpty) return n;
  return '${r['display_name'] ?? ''}'.split(',').first.trim();
}
