import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/room.dart';
import '../services/geocode.dart';
import '../services/location.dart';
import '../services/room_service.dart';
import '../theme.dart';

/// 방 화면의 인증 장소 줄. 방장은 여기서 장소를 정하거나 바꾼다.
class RoomPlaceCard extends StatelessWidget {
  const RoomPlaceCard({super.key, required this.place, required this.isHost, required this.onEdit});

  final RoomPlace? place;
  final bool isHost;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final p = place;
    if (p == null && !isHost) return const SizedBox.shrink();
    return Container(
      key: const Key('roomPlaceCard'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: ShapeDecoration(color: JdColors.togetherTint, shape: JdShapes.soft),
      child: Row(
        children: [
          Icon(p == null ? Icons.add_location_alt_outlined : Icons.place_rounded, color: JdColors.together),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p == null ? '장소 인증 (꺼짐)' : '장소 인증 · ${p.name}',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                Text(
                  p == null
                      ? '헬스장·도서관처럼 정한 곳 근처에서만 인증하게 할 수 있어요'
                      : '${p.radius}m 안에서만 인증돼요 · 같은 곳에서 30분 안에 함께 인증하면 보너스',
                  style: TextStyle(fontSize: 12, color: JdColors.subtle),
                ),
              ],
            ),
          ),
          if (isHost) TextButton(onPressed: onEdit, child: Text(p == null ? '정하기' : '바꾸기')),
        ],
      ),
    );
  }
}

/// 시트에서 고른 장소. 방을 만들기 전에 고를 때 쓴다.
class PlaceChoice {
  const PlaceChoice({required this.name, required this.lat, required this.lng, this.radius = 150});
  final String name;
  final double lat;
  final double lng;
  final int radius;

  RoomPlace get place => RoomPlace(name: name, radius: radius);
}

/// 지도를 처음 열 때 가운데 (서울 시청). 고른 곳이 있으면 그곳.
const _defaultCenter = LatLng(37.5665, 126.9780);

/// 방장이 인증 장소를 정하는 시트. 그 자리에 없어도 주소 검색이나 지도 누르기로 정할 수 있다.
/// [roomId]가 있으면 바로 저장하고 새 장소(지웠으면 지웠다는 표시)를 돌려준다.
/// [roomId]가 없으면(방을 만들기 전) 저장하지 않고 고른 [PlaceChoice]만 돌려준다.
class PlaceSetupSheet extends StatefulWidget {
  PlaceSetupSheet({
    super.key,
    this.rooms,
    this.roomId,
    this.current,
    this.initial,
    this.locator,
    this.search,
    bool? showMap,
  }) : showMap = showMap ?? mapEnabled;

  /// 테스트에서 지도 타일을 끄고 검색을 바꿔 끼우는 스위치.
  static bool mapEnabled = true;
  static PlaceSearch? searchOverride;

  final RoomService? rooms;
  final String? roomId;
  final RoomPlace? current;

  /// 방을 만들기 전에 이미 골라 둔 장소
  final PlaceChoice? initial;
  final Locator? locator;
  final PlaceSearch? search;

  /// 지도 타일을 그릴지. 테스트에서는 끈다.
  final bool showMap;

  @override
  State<PlaceSetupSheet> createState() => _PlaceSetupSheetState();
}

class _PlaceSetupSheetState extends State<PlaceSetupSheet> {
  late final _name = TextEditingController(text: widget.initial?.name ?? widget.current?.name ?? '');
  final _query = TextEditingController();
  final _map = MapController();
  late int _radius = widget.initial?.radius ?? widget.current?.radius ?? 150;
  late LatLng? _point = widget.initial == null ? null : LatLng(widget.initial!.lat, widget.initial!.lng);

  /// 지금 위치로 잡았을 때의 오차(m)
  double? _accuracy;
  List<PlaceHit>? _hits;
  bool _searching = false;
  bool _busy = false;
  String? _error;

  static const _radii = [100, 150, 300, 500];

  @override
  void dispose() {
    _name.dispose();
    _query.dispose();
    _map.dispose();
    super.dispose();
  }

  void _setPoint(LatLng p, {double? accuracy, String? suggestedName}) {
    setState(() {
      _point = p;
      _accuracy = accuracy;
      _error = null;
      if (suggestedName != null && _name.text.trim().isEmpty) {
        _name.text = suggestedName.length > 20 ? suggestedName.substring(0, 20) : suggestedName;
      }
    });
    if (widget.showMap) {
      try {
        _map.move(p, 16);
      } catch (_) {}
    }
  }

  Future<void> _locate() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final fix = await (widget.locator ?? currentFix)();
      if (mounted) _setPoint(LatLng(fix.lat, fix.lng), accuracy: fix.accuracy);
    } on LocationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '위치를 찾지 못했어요. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty || _searching) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _error = null;
      _hits = null;
    });
    try {
      final hits = await (widget.search ?? PlaceSetupSheet.searchOverride ?? searchPlaces)(q);
      if (mounted) setState(() => _hits = hits);
    } on GeocodeException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '검색하지 못했어요. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _pickHit(PlaceHit h) {
    setState(() => _hits = null);
    _setPoint(LatLng(h.lat, h.lng), suggestedName: h.name);
  }

  Future<void> _save({bool clear = false}) async {
    final rooms = widget.rooms;
    final roomId = widget.roomId;
    if (rooms == null || roomId == null) {
      // 방을 만들기 전: 저장하지 않고 고른 값만 돌려준다.
      if (clear) {
        Navigator.of(context).pop(const _Cleared());
      } else {
        Navigator.of(context).pop(
            PlaceChoice(name: _name.text.trim(), lat: _point!.latitude, lng: _point!.longitude, radius: _radius));
      }
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (clear) {
        await rooms.setPlace(roomId);
        if (mounted) Navigator.of(context).pop(const _Cleared());
      } else {
        final name = _name.text.trim();
        await rooms.setPlace(roomId, name: name, lat: _point!.latitude, lng: _point!.longitude, radius: _radius);
        if (mounted) Navigator.of(context).pop(RoomPlace(name: name, radius: _radius));
      }
    } catch (e) {
      if (mounted) setState(() => _error = roomErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _mapBox() {
    final p = _point;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        key: const Key('placeMap'),
        height: 200,
        child: FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: p ?? _defaultCenter,
            initialZoom: p == null ? 11 : 16,
            interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            onTap: _busy ? null : (_, latLng) => _setPoint(latLng),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'app.jeoduit',
            ),
            if (p != null)
              CircleLayer(circles: [
                CircleMarker(
                  point: p,
                  radius: _radius.toDouble(),
                  useRadiusInMeter: true,
                  color: JdColors.together.withValues(alpha: 0.18),
                  borderColor: JdColors.together,
                  borderStrokeWidth: 1.5,
                ),
              ]),
            if (p != null)
              MarkerLayer(markers: [
                Marker(
                  point: p,
                  width: 36,
                  height: 36,
                  alignment: Alignment.topCenter,
                  child: Icon(Icons.place_rounded, size: 36, color: JdColors.together),
                ),
              ]),
            // 지도 출처 표시 (OpenStreetMap 이용 조건)
            Align(
              alignment: Alignment.bottomRight,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                color: const Color(0xCCFFFFFF),
                child: const Text('© OpenStreetMap', style: TextStyle(fontSize: 10, color: Color(0xFF333333))),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canSave = !_busy && _point != null && _name.text.trim().isNotEmpty;
    final hits = _hits;
    final String pointLabel;
    if (_point == null) {
      pointLabel = widget.showMap ? '검색하거나 지도를 눌러 위치를 찍어 주세요' : '검색해서 위치를 골라 주세요';
    } else if (_accuracy != null) {
      pointLabel = '위치를 잡았어요 (오차 ${_accuracy!.round()}m)';
    } else {
      pointLabel = '위치를 골랐어요 · 지도를 눌러 옮길 수 있어요';
    }
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('인증 장소 정하기', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('그곳에 가지 않아도 검색이나 지도로 정할 수 있어요. 친구들은 이 근처에서만 인증할 수 있어요.',
              style: TextStyle(fontSize: 13, color: JdColors.subtle)),
          const SizedBox(height: 12),
          TextField(
            key: const Key('placeSearch'),
            controller: _query,
            enabled: !_busy,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: '주소나 장소 이름으로 찾기',
              hintText: '예: 서울대학교 중앙도서관',
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : IconButton(
                      key: const Key('placeSearchGo'),
                      tooltip: '찾기',
                      icon: const Icon(Icons.search_rounded),
                      onPressed: _busy ? null : _search,
                    ),
            ),
          ),
          if (hits != null) ...[
            const SizedBox(height: 6),
            if (hits.isEmpty)
              Text('찾는 곳이 없어요. 다른 이름이나 주소로 찾아보세요.', style: TextStyle(fontSize: 13, color: JdColors.subtle))
            else
              for (final h in hits)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.place_outlined, color: JdColors.together),
                  title: Text(h.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(h.address, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => _pickHit(h),
                ),
          ],
          const SizedBox(height: 10),
          if (widget.showMap) ...[_mapBox(), const SizedBox(height: 6)],
          Row(
            children: [
              Icon(_point == null ? Icons.touch_app_outlined : Icons.check_circle,
                  size: 16, color: _point == null ? JdColors.subtle : JdColors.together),
              const SizedBox(width: 6),
              Expanded(
                child: Text(pointLabel,
                    key: const Key('placePoint'), style: TextStyle(fontSize: 12, color: JdColors.subtle)),
              ),
              TextButton.icon(
                onPressed: _busy ? null : _locate,
                icon: const Icon(Icons.my_location, size: 16),
                label: const Text('지금 위치로'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          TextField(
            key: const Key('placeName'),
            controller: _name,
            maxLength: 20,
            enabled: !_busy,
            decoration: const InputDecoration(labelText: '장소 이름', hintText: '예: 학교 도서관, 동네 헬스장'),
            onChanged: (_) => setState(() {}),
          ),
          Wrap(
            spacing: 6,
            children: [
              for (final r in _radii)
                ChoiceChip(
                  label: Text('${r}m'),
                  selected: _radius == r,
                  onSelected: _busy ? null : (_) => setState(() => _radius = r),
                ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: JdColors.together),
            onPressed: canSave ? _save : null,
            child: Text(_busy ? '저장하는 중...' : '이 장소로 정하기'),
          ),
          if (widget.current != null || widget.initial != null)
            TextButton(
              onPressed: _busy ? null : () => _save(clear: true),
              child: Text('장소 인증 끄기', style: TextStyle(color: JdColors.subtle)),
            ),
        ],
      ),
    );
  }
}

/// 시트에서 장소를 지웠다는 표시
class _Cleared {
  const _Cleared();
}

/// 장소 시트를 열고 결과를 돌려준다. 바뀌지 않았으면 [current] 그대로.
Future<RoomPlace?> editRoomPlace(BuildContext context, RoomService rooms, String roomId, RoomPlace? current) async {
  final result = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    builder: (_) => PlaceSetupSheet(rooms: rooms, roomId: roomId, current: current),
  );
  if (result is _Cleared) return null;
  if (result is RoomPlace) return result;
  return current;
}

/// 방을 만들기 전에 장소를 고르는 시트. 끄면 null, 그냥 닫으면 [current] 그대로.
Future<PlaceChoice?> pickPlaceChoice(BuildContext context, PlaceChoice? current) async {
  final result = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    builder: (_) => PlaceSetupSheet(initial: current),
  );
  if (result is _Cleared) return null;
  if (result is PlaceChoice) return result;
  return current;
}
