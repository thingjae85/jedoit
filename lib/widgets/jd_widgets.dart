import 'package:flutter/material.dart';

import '../models/mission_record.dart';
import '../models/room.dart';
import '../services/profile_photos.dart';
import '../theme.dart';
import 'pixel_ui.dart';
import 'skin.dart';

/// 기기 시간 기준 날짜(시각 제거).
DateTime dayOf(DateTime t) {
  final local = t.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// 날짜별 기록. 키는 [dayOf] 값이다.
Map<DateTime, List<MissionRecord>> recordsByDay(Iterable<MissionRecord> records) {
  final map = <DateTime, List<MissionRecord>>{};
  for (final r in records) {
    map.putIfAbsent(dayOf(r.completedAt), () => []).add(r);
  }
  return map;
}

/// "● 혼자 미션"처럼 색 점이 붙은 분류 이름표.
class CategoryChip extends StatelessWidget {
  const CategoryChip({super.key, required this.label, required this.dot, required this.background, required this.foreground});

  CategoryChip.solo({super.key, required this.label})
      : dot = JdColors.solo,
        background = JdColors.soloTint,
        foreground = JdColors.soloText;

  CategoryChip.together({super.key, required this.label})
      : dot = JdColors.togetherFill,
        background = JdColors.togetherChip,
        foreground = JdColors.togetherText;

  final String label;
  final Color dot;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: ShapeDecoration(color: background, shape: JdShapes.tag),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: foreground)),
        ],
      ),
    );
  }
}

/// 둥근 네모 체크 표시(누르는 동작 없음).
class CheckSquare extends StatelessWidget {
  const CheckSquare({super.key, required this.checked, this.color, this.size = 24});

  final bool checked;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (JdColors.ocean) {
      // 바다 스킨: 다 한 칸에 물고기 도장.
      return Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          color: checked ? const Color(0xFFDCEDF9) : JdColors.cream,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(size * 0.3),
              side: BorderSide(color: checked ? JdColors.together : JdColors.edgeStrong, width: 1.5)),
        ),
        alignment: Alignment.center,
        child: checked ? SeaFish(size: size * 0.42) : null,
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: checked ? (color ?? JdColors.solo) : JdColors.cream,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(size * 0.3),
            side: checked ? BorderSide.none : BorderSide(color: JdColors.edgeStrong, width: 1.5)),
      ),
      child: checked ? Icon(Icons.check_rounded, size: size * 0.7, color: Colors.white) : null,
    );
  }
}

/// 달력의 날짜 칸. 완료 개수에 따라 색이 진해지고, 다 하면 체크가 된다.
class DayBlob extends StatelessWidget {
  const DayBlob({
    super.key,
    required this.count,
    this.full = false,
    this.today = false,
    this.future = false,
    this.selected = false,
    this.size = 36,
  });

  final int count;

  /// 오늘 할 미션을 모두 마친 날.
  final bool full;
  final bool today;
  final bool future;
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    // 홈의 이번 주 칸과 같은 색: 한 번 옅은 나무, 두 번 이상 나무, 다 하면 초록 체크.
    Color fg = JdColors.woodText;
    if (future || count == 0) {
      bg = today ? JdColors.cream : JdColors.paperDeep;
    } else if (full) {
      bg = JdColors.leaf;
      fg = Colors.white;
    } else if (count >= 2) {
      bg = JdColors.wood;
      fg = Colors.white;
    } else {
      bg = JdColors.woodLight;
    }
    final outlined = today || selected;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: bg,
        shape: CircleBorder(side: outlined ? BorderSide(color: JdColors.ink, width: 1.5) : BorderSide.none),
      ),
      child: full && !future
          ? Icon(Icons.check_rounded, size: size * 0.55, color: fg)
          : count > 0 && !future
              ? Text('$count', style: TextStyle(fontSize: size * 0.36, fontWeight: FontWeight.w700, color: fg))
              : null,
    );
  }
}

/// 이 아래의 친구 동그라미가 어느 방 사람인지 알려 준다. 방마다 프로필 사진이 다를 수 있다.
class AvatarRoom extends InheritedWidget {
  const AvatarRoom({super.key, required this.roomId, required super.child});

  final String roomId;

  static String? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AvatarRoom>()?.roomId;

  @override
  bool updateShouldNotify(AvatarRoom oldWidget) => roomId != oldWidget.roomId;
}

/// 친구 프로필. 프로필 사진이 있으면 사진을, 없으면 테마별 기본 도트 그림을 넣는다.
/// 사진은 [roomId](없으면 위의 [AvatarRoom]) 방에서 그 사람이 쓰는 사진이다.
class FriendAvatar extends StatelessWidget {
  const FriendAvatar({
    super.key,
    required this.name,
    required this.index,
    this.ring,
    this.size = 52,
    this.roomId,
    this.nicknameNo,
    this.photoUrl,
  });

  final String name;
  final int index;
  final Color? ring;
  final double size;
  final String? roomId;

  /// 같은 닉네임을 구분하는 번호. 모르면 같은 닉네임 중 첫 사람의 사진을 쓴다.
  final int? nicknameNo;

  /// 사진 주소를 직접 줄 때 (마이 탭의 기본 사진처럼 방과 상관없을 때).
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final photos = ProfilePhotos.instance;
    final room = roomId ?? AvatarRoom.of(context);
    if (photoUrl != null || photos == null || room == null) return _circle(photoUrl);
    return ListenableBuilder(
      listenable: photos,
      builder: (context, _) {
        photos.ensure(room);
        return _circle(photos.urlFor(room, name, nicknameNo));
      },
    );
  }

  Widget _photo(String url) => Image(
        image: ProfilePhotos.imageFor(url),
        key: ValueKey(url),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        // 사진을 받지 못하면 바탕(기본 얼굴이나 배경색)이 그대로 보인다.
        errorBuilder: (context, error, stack) => const SizedBox.shrink(),
        frameBuilder: (context, child, frame, sync) => sync || frame != null ? child : const SizedBox.shrink(),
      );

  Widget _circle(String? url) {
    final skin = JdColors.skin.name;
    if (_tileTheme(skin)) {
      if (url == null) {
        return SizedBox(
          width: size,
          height: size,
          child: Image.asset(
            defaultAvatarAsset(skin, index),
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, error, stack) => const SizedBox.shrink(),
          ),
        );
      }
      // 사진도 기본 타일과 같은 도트 네모 테두리에 넣는다.
      final px = size / 36;
      final shape = PixelBorder(
        step: px * 1.5,
        steps: 3,
        side: BorderSide(color: ring ?? _tileEdge(skin), width: px.clamp(1.5, 3)),
      );
      return Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        foregroundDecoration: ShapeDecoration(shape: shape),
        decoration: ShapeDecoration(color: JdColors.avatars[index % JdColors.avatars.length], shape: shape),
        child: _photo(url),
      );
    }
    // 나무 테마: 동그라미. 사진이 없으면 나무 도트를 반 픽셀 단위 배율로 또렷하게 키운다.
    final tree = ((size - 6) * 0.8 / 24 * 2).roundToDouble().clamp(1, 99) / 2 * 24;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(3),
      decoration: ShapeDecoration(
        shape: CircleBorder(side: BorderSide(color: ring ?? JdColors.seam, width: 2)),
      ),
      child: Container(
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          color: JdColors.avatars[index % JdColors.avatars.length],
          shape: const CircleBorder(),
        ),
        child: url != null
            ? SizedBox.expand(child: _photo(url))
            : Image.asset(
                defaultAvatarAsset(skin, index),
                width: tree,
                height: tree,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.none,
                errorBuilder: (context, error, stack) => const SizedBox.shrink(),
              ),
      ),
    );
  }
}

/// 프로필 사진이 없을 때 보이는 기본 도트 그림. 참가자 순서마다 색이 다르다.
/// 바다·딸기우유: 상어·토끼가 아래에서 빼꼼 내다보는 네모 타일(사진도 네모 테두리).
/// 나무: 얼굴 있는 나무를 동그라미 안에 (사진도 동그라미).
const defaultAvatarCount = 4;

bool _tileTheme(String skin) => skin == 'ocean' || skin == 'bunny';

String defaultAvatarAsset(String skin, int index) {
  final i = index % defaultAvatarCount;
  return _tileTheme(skin) ? 'assets/avatars/tile_${skin}_$i.png' : 'assets/avatars/tree_$i.png';
}

/// 타일 테두리 색. 사진도 같은 테두리에 넣는다.
Color _tileEdge(String skin) => switch (skin) {
      'bunny' => const Color(0xFFB96D89),
      _ => const Color(0xFF46578B),
    };

/// 공동 책상 요소 칸. 정리된 요소만큼 채운다.
class ElementBar extends StatelessWidget {
  const ElementBar({super.key, required this.earned, required this.total, this.goal, this.height = 22});

  final int earned;
  final int total;

  /// 목표 칸은 진한 테두리로 표시한다.
  final int? goal;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < total; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: Container(
              height: height,
              decoration: ShapeDecoration(
                color: i < earned ? JdColors.togetherFill : JdColors.cream,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                  side: i < earned
                      ? BorderSide.none
                      : BorderSide(
                          color: goal != null && i == goal! - 1 ? JdColors.together : JdColors.togetherEmpty,
                          width: 2,
                        ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 챌린지 종류 아이콘
IconData challengeIcon(ChallengeKind kind) => switch (kind) {
      ChallengeKind.tidy => Icons.cleaning_services_outlined,
      ChallengeKind.reading => Icons.menu_book_outlined,
      ChallengeKind.study => Icons.edit_note,
      ChallengeKind.exercise => Icons.directions_run,
      ChallengeKind.custom => Icons.add_circle_outline,
    };
