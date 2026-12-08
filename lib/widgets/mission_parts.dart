import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/mission.dart';
import '../models/mission_record.dart';
import '../services/location.dart';
import '../theme.dart';
import 'pixel_ui.dart';

/// 갈래 이름표: 색 칸 + 이름. 특별 미션이면 별이 붙는다.
class CategoryBadge extends StatelessWidget {
  const CategoryBadge({super.key, required this.category, this.special = false, this.small = false});

  final MissionCategory category;
  final bool special;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final size = small ? 11.0 : 12.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: EdgeInsets.symmetric(horizontal: small ? 6 : 8, vertical: small ? 2 : 3),
          decoration: ShapeDecoration(
            color: category.color.withValues(alpha: 0.16),
            shape: PixelBorder(step: 2, steps: 1, side: BorderSide(color: category.color, width: 1)),
          ),
          child: Text(category.label,
              style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: _darker(category.color))),
        ),
        if (special) ...[
          const SizedBox(width: 4),
          Container(
            padding: EdgeInsets.symmetric(horizontal: small ? 6 : 8, vertical: small ? 2 : 3),
            decoration: const ShapeDecoration(
              color: Color(0xFFFFF1C2),
              shape: PixelBorder(step: 2, steps: 1, side: BorderSide(color: Color(0xFFD9A21B), width: 1)),
            ),
            child: Text('특별',
                style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: const Color(0xFF8A6100))),
          ),
        ],
      ],
    );
  }
}

Color _darker(Color c) => Color.lerp(c, Colors.black, 0.35)!;

/// 갈래 색 바탕에 미션 아이콘.
class MissionIcon extends StatelessWidget {
  const MissionIcon({super.key, required this.mission, this.size = 40, this.done = false});

  final Mission mission;
  final double size;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final c = mission.category.color;
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(
        color: done ? JdColors.paperDeep : c.withValues(alpha: 0.18),
        shape: PixelBorder(step: size >= 48 ? 4 : 3, steps: 2, side: BorderSide(color: done ? JdColors.seamDark : c, width: 1.5)),
      ),
      child: Icon(done ? Icons.check_rounded : mission.icon, size: size * 0.52, color: done ? JdColors.faint : _darker(c)),
    );
  }
}

/// "약 5분 · 타이머 · +12" 한 줄.
String missionMetaLine(Mission mission, int level) {
  final goal = mission.goalAt(level);
  final parts = [
    if (goal != null && mission.hasLevels) goal.label,
    '약 ${mission.minutesAt(level)}분',
    mission.proof.label,
  ];
  return parts.join(' · ');
}

/// 코인 표시 (+12).
class RewardTag extends StatelessWidget {
  const RewardTag({super.key, required this.coins, this.muted = false});
  final int coins;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Opacity(opacity: muted ? 0.4 : 1, child: const PixelCoin(size: 13)),
        const SizedBox(width: 3),
        Text('+$coins',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: muted ? JdColors.faint : JdColors.woodText,
                fontFeatures: const [FontFeature.tabularFigures()])),
      ],
    );
  }
}

/// 난이도 세 칸. 어느 칸을 골라도 완료로 인정하고, 보상 차이는 작다.
class LevelPicker extends StatelessWidget {
  const LevelPicker({super.key, required this.mission, required this.level, required this.onChanged});

  final Mission mission;
  final int level;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              button: true,
              selected: i == level,
              child: InkWell(
                key: ValueKey('level-$i'),
                onTap: onChanged == null ? null : () => onChanged!(i),
                customBorder: JdShapes.chip,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
                  decoration: ShapeDecoration(
                    color: i == level ? JdColors.soloTint : JdColors.cream,
                    shape: i == level ? JdShapes.chipOn : JdShapes.chip,
                  ),
                  child: Column(
                    children: [
                      Text(kLevelNames[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: i == level ? JdColors.soloText : JdColors.subtle)),
                      const SizedBox(height: 2),
                      Text(mission.goals[i].label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: JdColors.ink)),
                      const SizedBox(height: 2),
                      RewardTag(coins: mission.rewardAt(i), muted: i != level),
                    ],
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

/// 사진 한 칸: 비어 있으면 카메라·앨범 버튼, 있으면 미리보기와 빼기.
class PhotoSlot extends StatelessWidget {
  const PhotoSlot({
    super.key,
    required this.photo,
    required this.onCamera,
    required this.onAlbum,
    required this.onRemove,
    this.label,
    this.busy = false,
    this.aspect = 4 / 3,
    this.compact = false,
  });

  /// base64 JPEG
  final String? photo;
  final VoidCallback? onCamera;
  final VoidCallback? onAlbum;
  final VoidCallback? onRemove;
  final String? label;
  final bool busy;
  final double aspect;

  /// 좁은 칸(전후 비교)에서는 버튼을 아이콘으로 줄인다.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = photo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(label!, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: JdColors.subtle)),
          ),
        AspectRatio(
          aspectRatio: aspect,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: ShapeDecoration(color: JdColors.paperDeep, shape: JdShapes.soft),
            child: p != null
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(base64Decode(p), fit: BoxFit.cover, gaplessPlayback: true),
                      Positioned(
                        right: 4,
                        top: 4,
                        child: Material(
                          color: Colors.black54,
                          shape: const CircleBorder(),
                          child: IconButton(
                            tooltip: '사진 빼기',
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            color: Colors.white,
                            icon: const Icon(Icons.close_rounded),
                            onPressed: onRemove,
                          ),
                        ),
                      ),
                    ],
                  )
                : Center(
                    child: busy
                        ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
                        : Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: compact
                                ? [
                                    IconButton.outlined(
                                        tooltip: '카메라로 찍기',
                                        onPressed: onCamera,
                                        icon: const Icon(Icons.photo_camera_outlined)),
                                    IconButton.outlined(
                                        tooltip: '앨범에서 고르기',
                                        onPressed: onAlbum,
                                        icon: const Icon(Icons.photo_library_outlined)),
                                  ]
                                : [
                                    OutlinedButton.icon(
                                        onPressed: onCamera,
                                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                                        label: const Text('카메라')),
                                    OutlinedButton.icon(
                                        onPressed: onAlbum,
                                        icon: const Icon(Icons.photo_library_outlined, size: 18),
                                        label: const Text('앨범')),
                                  ],
                          ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// 기록 한 줄에 붙일 짧은 결과들 (12:30 · 1.2km · 😊 · 기본 목표).
List<String> recordFacts(MissionRecord r) {
  final facts = <String>[];
  final s = r.seconds;
  if (s != null && s > 0) facts.add(durationLabel(Duration(seconds: s)));
  final m = r.meters;
  if (m != null && m > 0) facts.add(distanceLabel(m));
  final e = emotionEmoji(r.emotion);
  if (e != null) facts.add(e);
  final song = r.data['song'] as String?;
  if (song != null && song.isNotEmpty) {
    final artist = r.data['artist'] as String?;
    facts.add('♪ $song${artist == null || artist.isEmpty ? '' : ' - $artist'}');
  }
  if (r.level != null) facts.add(kLevelNames[r.level!.clamp(0, 2)]);
  if (r.data['letterId'] != null) {
    final days = (r.data['days'] as num?)?.toInt();
    if (days != null) facts.add('$days일 뒤 도착');
  }
  return facts;
}

/// 1분 미만은 초, 그 위는 분(과 초).
String durationLabel(Duration d) {
  final total = d.inSeconds;
  if (total < 60) return '$total초';
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  if (h > 0) return '$h시간 $m분';
  return s == 0 ? '$m분' : '$m분 $s초';
}
