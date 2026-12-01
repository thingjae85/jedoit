import 'package:flutter/material.dart';

import '../models/room.dart';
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

/// 방장이 인증 장소를 정하는 시트. 정했으면 새 장소, 지웠으면 null을 [onSaved]로 알린다.
class PlaceSetupSheet extends StatefulWidget {
  const PlaceSetupSheet({super.key, required this.rooms, required this.roomId, this.current, this.locator});

  final RoomService rooms;
  final String roomId;
  final RoomPlace? current;
  final Locator? locator;

  @override
  State<PlaceSetupSheet> createState() => _PlaceSetupSheetState();
}

class _PlaceSetupSheetState extends State<PlaceSetupSheet> {
  late final _name = TextEditingController(text: widget.current?.name ?? '');
  late int _radius = widget.current?.radius ?? 150;
  GeoFix? _fix;
  bool _busy = false;
  String? _error;

  static const _radii = [100, 150, 300, 500];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final fix = await (widget.locator ?? currentFix)();
      if (mounted) setState(() => _fix = fix);
    } on LocationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '위치를 찾지 못했어요. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save({bool clear = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (clear) {
        await widget.rooms.setPlace(widget.roomId);
        if (mounted) Navigator.of(context).pop(const _Cleared());
      } else {
        final name = _name.text.trim();
        await widget.rooms.setPlace(widget.roomId, name: name, lat: _fix!.lat, lng: _fix!.lng, radius: _radius);
        if (mounted) Navigator.of(context).pop(RoomPlace(name: name, radius: _radius));
      }
    } catch (e) {
      if (mounted) setState(() => _error = roomErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSave = !_busy && _fix != null && _name.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('인증 장소 정하기', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('지금 서 있는 곳이 인증 장소가 돼요. 친구들은 이 근처에서만 인증할 수 있어요.',
              style: TextStyle(fontSize: 13, color: JdColors.subtle)),
          const SizedBox(height: 12),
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
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _locate,
            icon: Icon(_fix == null ? Icons.my_location : Icons.check_circle, color: JdColors.together),
            label: Text(_fix == null
                ? '지금 위치로 정하기'
                : '위치를 잡았어요${_fix!.accuracy == null ? '' : ' (오차 ${_fix!.accuracy!.round()}m)'}'),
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
          if (widget.current != null)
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
