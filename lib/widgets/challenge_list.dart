import 'package:flutter/material.dart';

import '../models/room.dart';
import '../theme.dart';
import 'jd_widgets.dart';
import 'pixel_ui.dart';

/// 한국 날짜(자정 기준). 챌린지 하루는 한국 시간으로 센다.
DateTime kstDay(DateTime t) {
  final k = t.toUtc().add(const Duration(hours: 9));
  return DateTime.utc(k.year, k.month, k.day);
}

bool sameDate(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// 진행 중인 방의 오늘 일차(1부터). 시작 전이면 null.
int? roomDayNumber(RoomSummary s, DateTime now) {
  final start = s.startsAt;
  if (start == null) return null;
  final d = kstDay(now).difference(kstDay(start)).inDays + 1;
  if (d < 1) return null;
  return d.clamp(1, s.days);
}

/// 내가 참여 중인 방과 그 방의 참가자, 내 인증.
class JoinedRoom {
  const JoinedRoom(this.id, this.summary, this.members, {this.mine = const [], this.mineLoaded = true});

  final String id;
  final RoomSummary summary;
  final List<RoomMember> members;
  final List<MyCheckin> mine;

  /// [mine]을 서버에서 제대로 받았는지. 못 받았으면 '인증 필요'로 단정하지 않는다.
  final bool mineLoaded;

  RoomStatus statusAt(DateTime now) => summary.statusAt(now);

  /// 오늘 인증해야 하는 방: 진행 중인 방만. 모집 중·시작 예정·끝난 방은 빠진다.
  bool dueToday(DateTime now) => statusAt(now) == RoomStatus.active;

  /// 오늘(한국 날짜) 내 인증이 있는지.
  bool doneToday(DateTime now) {
    final today = kstDay(now);
    return mine.any((c) => c.valid && sameDate(c.date, today));
  }

  /// 대기 중: 모집 중이거나 시작 예정.
  bool waiting(DateTime now) {
    final s = statusAt(now);
    return s == RoomStatus.recruiting || s == RoomStatus.scheduled;
  }
}

/// 챌린지 목록 필터
enum ChallengeFilter {
  all('전체'),
  due('인증 필요'),
  done('인증 완료'),
  waiting('대기 중');

  const ChallengeFilter(this.label);
  final String label;

  bool test(JoinedRoom r, DateTime now) => switch (this) {
        ChallengeFilter.all => true,
        ChallengeFilter.due => r.dueToday(now) && !r.doneToday(now),
        ChallengeFilter.done => r.dueToday(now) && r.doneToday(now),
        ChallengeFilter.waiting => r.waiting(now),
      };
}

/// 오늘의 챌린지 요약: 인증할 방 수, 마친 방 수, 진행률. 누르면 목록을 '인증 필요'로 거른다.
class TodayChallengeSummary extends StatelessWidget {
  const TodayChallengeSummary({super.key, required this.rooms, required this.now, required this.onTap});

  final List<JoinedRoom> rooms;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final due = rooms.where((r) => r.dueToday(now)).toList();
    final done = due.where((r) => r.doneToday(now)).length;
    final left = due.length - done;
    final ratio = due.isEmpty ? 0.0 : done / due.length;

    final String title;
    final String note;
    final IconData icon;
    if (due.isEmpty) {
      title = '오늘 인증할 챌린지가 없어요';
      note = rooms.isEmpty ? '친구와 챌린지를 시작하면 오늘 할 일을 여기서 알려 줘요' : '진행 중인 챌린지가 시작되면 여기서 알려 줘요';
      icon = Icons.wb_sunny_outlined;
    } else if (left == 0) {
      title = '오늘 인증을 모두 마쳤어요';
      note = '챌린지 ${due.length}개 모두 완료! 친구들 인증에 응원을 남겨 보세요';
      icon = Icons.celebration_outlined;
    } else {
      title = '오늘 인증 $left개 남았어요';
      note = '눌러서 인증할 챌린지만 볼 수 있어요';
      icon = Icons.photo_camera_outlined;
    }

    return Material(
      key: const Key('todaySummary'),
      color: JdColors.cream,
      shape: JdShapes.card,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: due.isEmpty || left == 0 ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: JdColors.togetherTint, borderRadius: BorderRadius.circular(12)),
                    child: Icon(icon, color: JdColors.together, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('오늘의 챌린지', style: TextStyle(fontSize: 12, color: JdColors.subtle, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(title,
                            key: const Key('todayTitle'),
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                      ],
                    ),
                  ),
                  if (due.isNotEmpty)
                    Text('${(ratio * 100).round()}%',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: JdColors.togetherText)),
                ],
              ),
              if (due.isNotEmpty) ...[
                const SizedBox(height: 14),
                SoftBar(value: ratio, color: JdColors.together),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _Count(label: '오늘 할 것', value: due.length),
                    const SizedBox(width: 8),
                    _Count(label: '완료', value: done),
                    const SizedBox(width: 8),
                    _Count(label: '남음', value: left),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Text(note, style: TextStyle(fontSize: 12, color: JdColors.subtle)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.label, required this.value});
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: JdColors.paper, borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: JdColors.subtle)),
            ),
            Text('$value', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }
}

/// 챌린지 목록 필터 줄
class ChallengeFilterBar extends StatelessWidget {
  const ChallengeFilterBar({super.key, required this.selected, required this.counts, required this.onSelect});

  final ChallengeFilter selected;
  final Map<ChallengeFilter, int> counts;
  final ValueChanged<ChallengeFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final f in ChallengeFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                key: Key('filter-${f.name}'),
                visualDensity: VisualDensity.compact,
                labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                label: Text('${f.label} ${counts[f] ?? 0}'),
                selected: f == selected,
                showCheckmark: false,
                onSelected: (_) => onSelect(f),
              ),
            ),
        ],
      ),
    );
  }
}

/// 챌린지 목록 한 줄: 종류 아이콘, 이름, 일차 또는 모집 인원, 참가자 수, 오늘 내 인증, 공동 진행률.
class ChallengeRow extends StatelessWidget {
  const ChallengeRow({super.key, required this.room, required this.now, required this.onTap});

  final JoinedRoom room;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = room.summary;
    final status = room.statusAt(now);
    final people = s.activeCount;
    final day = roomDayNumber(s, now);
    final goal = s.goal ?? s.totalElements;
    final ratio = goal <= 0 ? 0.0 : (s.earned / goal).clamp(0.0, 1.0).toDouble();

    final String detail = switch (status) {
      RoomStatus.recruiting => '모집 중 · $people/4명',
      RoomStatus.scheduled => '${s.startsAt == null ? '' : '${s.startsAt!.toLocal().month}월 ${s.startsAt!.toLocal().day}일 시작 · '}$people명',
      RoomStatus.active => '${day ?? 1}일차 / ${s.days}일 · $people명',
      _ => '${s.days}일 · $people명',
    };

    final (String badge, Color fg, Color bg) = switch (status) {
      RoomStatus.active when !room.mineLoaded => ('확인 못 함', JdColors.subtle, JdColors.paperDeep),
      RoomStatus.active when room.doneToday(now) => ('인증 완료', Colors.white, JdColors.leaf),
      RoomStatus.active => ('인증 필요', Colors.white, JdColors.together),
      RoomStatus.recruiting => ('모집 중', JdColors.togetherText, JdColors.togetherChip),
      RoomStatus.scheduled => ('시작 예정', JdColors.woodText, JdColors.paperDeep),
      RoomStatus.finished => ('끝남', JdColors.subtle, JdColors.paperDeep),
      _ => ('닫힘', JdColors.subtle, JdColors.paperDeep),
    };

    return Material(
      key: Key('challenge-${room.id}'),
      color: JdColors.cream,
      shape: JdShapes.card,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: JdColors.togetherTint, borderRadius: BorderRadius.circular(12)),
                child: Icon(challengeIcon(s.kind), color: JdColors.together, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(detail, style: TextStyle(fontSize: 12, color: JdColors.subtle)),
                    if (status == RoomStatus.active) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: SoftBar(value: ratio, color: JdColors.together, height: 6)),
                          const SizedBox(width: 8),
                          Text('함께 ${(ratio * 100).round()}%',
                              style: TextStyle(fontSize: 11, color: JdColors.faint, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: ShapeDecoration(color: bg, shape: const StadiumBorder()),
                child: Text(badge, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
