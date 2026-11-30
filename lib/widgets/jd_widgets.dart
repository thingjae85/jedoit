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
            // 사진이 없으면 테마마다 다른 기본 사람 그림.
            CustomPaint(painter: _DefaultFacePainter(JdColors.skin.name)),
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

/// 프로필 사진이 없을 때의 사람 모양 그림. 테마마다 꾸밈이 다르다.
/// 나무: 머리에 새싹, 바다: 상어 모자, 딸기우유: 토끼 귀와 리본.
class _DefaultFacePainter extends CustomPainter {
  const _DefaultFacePainter(this.skin);

  final String skin;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final body = Paint()..color = switch (skin) {
      'ocean' => const Color(0xFF7FA6C9),
      'bunny' => const Color(0xFFF2A7BE),
      _ => const Color(0xFFC9A27E),
    };
    final head = Offset(w / 2, h * 0.42);
    final r = w * 0.19;

    // 테마 꾸밈 (머리 뒤쪽)
    if (skin == 'bunny') {
      final ear = Paint()..color = const Color(0xFFFFFFFF);
      final inner = Paint()..color = const Color(0xFFF7C6D5);
      for (final dx in [-0.42, 0.42]) {
        final c = Offset(head.dx + r * dx * 1.6, head.dy - r * 1.55);
        canvas.drawOval(Rect.fromCenter(center: c, width: r * 0.75, height: r * 1.7), ear);
        canvas.drawOval(Rect.fromCenter(center: c, width: r * 0.35, height: r * 1.2), inner);
      }
    } else if (skin == 'ocean') {
      // 상어 모자: 머리를 감싸는 후드와 위쪽 지느러미
      final hood = Paint()..color = const Color(0xFF5E87AE);
      canvas.drawPath(
          Path()
            ..moveTo(head.dx - r * 0.35, head.dy - r * 0.9)
            ..lineTo(head.dx + r * 0.15, head.dy - r * 1.9)
            ..lineTo(head.dx + r * 0.55, head.dy - r * 0.85)
            ..close(),
          hood);
      canvas.drawCircle(head, r * 1.25, hood);
    }

    // 몸과 머리
    canvas.drawPath(
        Path()
          ..moveTo(w * 0.14, h * 1.02)
          ..quadraticBezierTo(w * 0.16, h * 0.66, w / 2, h * 0.66)
          ..quadraticBezierTo(w * 0.84, h * 0.66, w * 0.86, h * 1.02)
          ..close(),
        body);
    canvas.drawCircle(head, r, Paint()..color = const Color(0xFFFFE9D6));

    if (skin == 'ocean') {
      // 후드 앞쪽 이빨
      final tooth = Paint()..color = const Color(0xFFFFFFFF);
      for (var i = 0; i < 4; i++) {
        final x = head.dx - r * 0.75 + i * r * 0.5;
        canvas.drawPath(
            Path()
              ..moveTo(x, head.dy - r * 0.95)
              ..lineTo(x + r * 0.5, head.dy - r * 0.95)
              ..lineTo(x + r * 0.25, head.dy - r * 0.6)
              ..close(),
            tooth);
      }
    } else if (skin == 'bunny') {
      // 리본
      final bow = Paint()..color = const Color(0xFFE8668C);
      final c = Offset(head.dx + r * 0.75, head.dy - r * 0.8);
      canvas.drawPath(
          Path()
            ..moveTo(c.dx, c.dy)
            ..lineTo(c.dx - r * 0.5, c.dy - r * 0.3)
            ..lineTo(c.dx - r * 0.5, c.dy + r * 0.3)
            ..close()
            ..moveTo(c.dx, c.dy)
            ..lineTo(c.dx + r * 0.5, c.dy - r * 0.3)
            ..lineTo(c.dx + r * 0.5, c.dy + r * 0.3)
            ..close(),
          bow);
      canvas.drawCircle(c, r * 0.14, bow);
    } else {
      // 새싹
      final leaf = Paint()..color = const Color(0xFF7DB46C);
      final stem = Paint()
        ..color = const Color(0xFF5E9A50)
        ..strokeWidth = w * 0.025
        ..style = PaintingStyle.stroke;
      final top = Offset(head.dx, head.dy - r * 1.05);
      canvas.drawLine(top, Offset(top.dx, top.dy - r * 0.5), stem);
      canvas.drawOval(Rect.fromCenter(center: Offset(top.dx - r * 0.3, top.dy - r * 0.6), width: r * 0.6, height: r * 0.32), leaf);
      canvas.drawOval(Rect.fromCenter(center: Offset(top.dx + r * 0.3, top.dy - r * 0.7), width: r * 0.6, height: r * 0.32), leaf);
    }

    // 눈
    final eye = Paint()..color = const Color(0xFF4A3B33);
    canvas.drawCircle(Offset(head.dx - r * 0.38, head.dy + r * 0.05), r * 0.12, eye);
    canvas.drawCircle(Offset(head.dx + r * 0.38, head.dy + r * 0.05), r * 0.12, eye);
  }

  @override
  bool shouldRepaint(_DefaultFacePainter oldDelegate) => oldDelegate.skin != skin;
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
