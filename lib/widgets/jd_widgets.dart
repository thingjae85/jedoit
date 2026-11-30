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
          Container(width: 8, height: 8, color: dot),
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
          shape: PixelBorder(
              step: size / 8,
              steps: 1,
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
        shape: PixelBorder(
            step: size / 8,
            steps: 1,
            side: BorderSide(color: JdColors.edgeStrong, width: 1.5)),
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
        shape: PixelBorder(
            step: size / 10,
            steps: 1,
            side: outlined ? BorderSide(color: JdColors.edgeStrong, width: 1.5) : BorderSide.none),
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

/// 친구 동그라미. 프로필 사진이 있으면 사진을, 없으면 이름 첫 글자를 넣는다.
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

  Widget _circle(String? url) {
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
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 사진이 없으면 테마마다 다른 기본 도트 그림.
            CustomPaint(painter: _DefaultFacePainter(JdColors.skin.name, index)),
            if (url != null)
              Image(
                image: ProfilePhotos.imageFor(url),
                key: ValueKey(url),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                // 사진을 받지 못하면 첫 글자가 그대로 보인다.
                errorBuilder: (context, error, stack) => const SizedBox.shrink(),
                frameBuilder: (context, child, frame, sync) => sync || frame != null ? child : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }
}

/// 프로필 사진이 없을 때 보이는 도트 그림. 테마마다 다르다.
/// 나무: 얼굴 달린 새싹, 바다: 이빨 보이는 상어, 딸기우유: 리본. 20×20칸, 한 글자가 한 칸이고 '.'은 빈칸이다.
const _faceArt = {
  'wood': (
    [
      '....................',
      '..oooo........oooo..',
      '.oGGGGo......oHHGGo.',
      'oGHHGGGo....oGGHGGGo',
      'oGHGGGGGo..oGGGGGGdo',
      'oGGGGGGddooddGGGGddo',
      '.oGGGddddoodddGGddo.',
      '..oddddo.os.oddddo..',
      '...oooo.oso..oooo...',
      '........oso.........',
      '......oooooooo......',
      '....ooccccccccoo....',
      '...occCCccccccccco..',
      '..occCccccccccccco..',
      '..occcoccccccocccco.',
      '..occcoccccccoccco..',
      '..ocppccccccccppco..',
      '...occccccmmcccco...',
      '....ooccccccccoo....',
      '......oooooooo......',
    ],
    {'o': Color(0xFF4B3A2E), 's': Color(0xFF5FA84A), 'G': Color(0xFF8FD16A), 'H': Color(0xFFC8F0A0), 'd': Color(0xFF5FA84A), 'c': Color(0xFFF3D2A8), 'C': Color(0xFFFFF0DC), 'p': Color(0xFFF4A0A8), 'm': Color(0xFFC0566A)},
  ),
  'ocean': (
    [
      '.........oo.........',
      '........obbo........',
      '.......obbbbo.......',
      '......obbbbbo.......',
      '....oooobbbbboooo...',
      '...obbbbbbbbbbbbbo..',
      '..obbBbbbbbbbbbbbbo.',
      '.obbBbbbbbbbbbbbbbbo',
      '.obbbbobbbbbbbobbbbo',
      '.obbbbobbbbbbbobbbbo',
      '.obpbbbbbbbbbbbbpbbo',
      '.oooooooooooooooooo.',
      '.orwwwwwwwwwwwwwwwro',
      '.orrwrrwrrwrrwrrwrro',
      '.orrrrrrppppprrrrrro',
      '.orrwrrwrrwrrwrrwrro',
      '.orwwwwwwwwwwwwwwwro',
      '.oooooooooooooooooo.',
      '..olllllllllllllll..',
      '...oooooooooooooo...',
    ],
    {'o': Color(0xFF2F4A6B), 'b': Color(0xFF6F9FD6), 'B': Color(0xFFA9CDF2), 'r': Color(0xFF9B3048), 'w': Color(0xFFFFFFFF), 'p': Color(0xFFF2A0B4), 'l': Color(0xFFE3F0FB), 'L': Color(0xFFFFFFFF)},
  ),
  'bunny': (
    [
      '....................',
      '....................',
      '.ooo............ooo.',
      'oRRRoo........ooRRRo',
      'oRHHRRoo....ooRRHHRo',
      'oRHRRRRRooooRRRRRHRo',
      'oRRRRRRRokkoRRRRRRRo',
      'oRRRRRRrokkorRRRRRRo',
      'oRRRRRrrokkorrRRRRRo',
      'oRRRrrrrokkorrrrRRRo',
      'oRrrrrroooooorrrrrRo',
      '.oooooo.oRRo.oooooo.',
      '.......oRrrRo.......',
      '......oRroorRo......',
      '.....oRro..orRo.....',
      '.....oro....oro.....',
      '......o......o......',
      '....................',
      '....................',
      '....................',
    ],
    {'o': Color(0xFF6B2A40), 'R': Color(0xFFF07A9C), 'H': Color(0xFFFFD3E0), 'r': Color(0xFFC9466C), 'k': Color(0xFFB8304F), 'K': Color(0xFFF7A1B8)},
  ),
};

/// 한 방에서 모두 기본 그림이어도 헷갈리지 않게, 참가자 순서마다 주 색을 바꾼다.
/// 테마별로 [_faceArt]의 몇 가지 글자 색만 덮어쓴다.
const _faceVariants = {
  'wood': [
    <String, Color>{},
    {'G': Color(0xFFF2C94C), 'H': Color(0xFFFFEDB0), 'd': Color(0xFFC99A2E)}, // 노란 잎
    {'G': Color(0xFFF4A3B5), 'H': Color(0xFFFFD9E2), 'd': Color(0xFFD1708A)}, // 분홍 잎
    {'G': Color(0xFF7FCFD4), 'H': Color(0xFFC9F1F2), 'd': Color(0xFF3F9AA2)}, // 청록 잎
    {'G': Color(0xFFF2A065), 'H': Color(0xFFFFD6B0), 'd': Color(0xFFCC6A32)}, // 단풍 잎
  ],
  'ocean': [
    <String, Color>{},
    {'b': Color(0xFFA3AEB9), 'B': Color(0xFFD6DDE4)}, // 회색 상어
    {'b': Color(0xFFA98BD6), 'B': Color(0xFFD9CBF2)}, // 보라 상어
    {'b': Color(0xFF6CC3B5), 'B': Color(0xFFB9EBE2)}, // 청록 상어
    {'b': Color(0xFFF09AB0), 'B': Color(0xFFFFD3DE)}, // 분홍 상어
  ],
  'bunny': [
    <String, Color>{},
    {'R': Color(0xFFB58BE6), 'H': Color(0xFFE6D6FA), 'r': Color(0xFF8A5CC4), 'k': Color(0xFF6C3FA3)}, // 보라 리본
    {'R': Color(0xFF7FB2E8), 'H': Color(0xFFD3E6FA), 'r': Color(0xFF4F86C4), 'k': Color(0xFF2C639A)}, // 파란 리본
    {'R': Color(0xFFF2C14E), 'H': Color(0xFFFFEBB5), 'r': Color(0xFFCF9622), 'k': Color(0xFFB07812)}, // 노란 리본
    {'R': Color(0xFF7FCF9E), 'H': Color(0xFFCFF2DD), 'r': Color(0xFF479C6A), 'k': Color(0xFF2B7550)}, // 초록 리본
  ],
};

class _DefaultFacePainter extends CustomPainter {
  const _DefaultFacePainter(this.skin, this.index);

  final String skin;
  final int index;

  @override
  void paint(Canvas canvas, Size size) {
    final key = _faceArt.containsKey(skin) ? skin : 'wood';
    final (rows, base) = _faceArt[key]!;
    final variants = _faceVariants[key]!;
    final colors = {...base, ...variants[index % variants.length]};
    // 동그라미 안쪽 75% 정도에 그린다. 칸 크기를 정수 픽셀에 가깝게 맞춰 도트가 또렷하게 보이게 한다.
    final raw = size.shortestSide * 0.75 / rows.length;
    final cell = raw < 0.5 ? raw : (raw * 2).roundToDouble() / 2;
    final art = cell * rows.length;
    final origin = Offset(((size.width - art) / 2 * 2).roundToDouble() / 2, ((size.height - art) / 2 * 2).roundToDouble() / 2);
    final paint = Paint()..isAntiAlias = false;
    for (var y = 0; y < rows.length; y++) {
      final row = rows[y];
      for (var x = 0; x < row.length; x++) {
        final c = colors[row[x]];
        if (c == null) continue;
        paint.color = c;
        canvas.drawRect(Rect.fromLTWH(origin.dx + x * cell, origin.dy + y * cell, cell, cell), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DefaultFacePainter oldDelegate) => oldDelegate.skin != skin || oldDelegate.index != index;
}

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
                shape: PixelBorder(
                  step: 2,
                  steps: 1,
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
