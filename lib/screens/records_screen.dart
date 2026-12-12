import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/mission.dart';
import '../models/mission_record.dart';
import '../models/room.dart';
import '../services/record_repository.dart';
import '../theme.dart';
import '../widgets/jd_widgets.dart';
import '../widgets/mission_parts.dart';
import '../widgets/pixel_ui.dart';
import '../widgets/skin.dart';
import 'collection_screens.dart';
import 'mission_screen.dart' show BeforeAfterPair;

/// 기록 탭: 이번 달 요약, 성취 달력, 보관함(사진·도감·편지·챌린지), 고른 날의 기록.
/// 기록 하나 삭제·전체 삭제는 확인창을 거친다.
class RecordsScreen extends StatefulWidget {
  const RecordsScreen({
    super.key,
    required this.repository,
    this.onPickMission,
    this.initialDay,
    this.loadChallenges,
    this.onOpenChallenge,
    this.countLetters,
    this.onOpenLetters,
  });

  final RecordRepository repository;

  /// 기록이 없을 때 '미션 고르기'를 누르면 부른다. 없으면 이전 화면으로 돌아간다.
  final VoidCallback? onPickMission;

  /// 처음 고를 날짜. 없으면 오늘.
  final DateTime? initialDay;

  /// 내가 참여한 챌린지들을 불러온다. 없으면(로그인 전 등) 챌린지 기록 칸을 잠근다.
  final Future<List<ChallengeHistory>> Function()? loadChallenges;

  /// 챌린지 하나를 누르면 그 방 화면(진행도·단톡방·인증)을 연다.
  final Future<void> Function(String roomId)? onOpenChallenge;

  /// 편지함에 있는 편지 수. 없으면 편지함 칸을 숨긴다.
  final Future<int> Function()? countLetters;

  /// 편지함을 연다.
  final Future<void> Function()? onOpenLetters;

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  List<MissionRecord>? _records; // null이면 불러오는 중
  bool _loadFailed = false;
  bool _deleting = false;
  late DateTime _selected = dayOf(widget.initialDay ?? DateTime.now());
  late DateTime _month = DateTime(_selected.year, _selected.month);

  /// 기록을 종류별로 모아 보는 기준. null이면 달력으로 본다.
  _RecordFilter? _filter;

  int? _challengeCount;
  int? _letterCount;

  @override
  void initState() {
    super.initState();
    _load();
    _loadCounts();
  }

  Future<void> _load() async {
    try {
      final records = await widget.repository.loadAll();
      if (!mounted) return;
      setState(() {
        _records = records;
        _loadFailed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  /// 보관함 칸의 개수. 못 세면 숫자 없이 둔다.
  Future<void> _loadCounts() async {
    final challenges = widget.loadChallenges;
    if (challenges != null) {
      try {
        final n = (await challenges()).length;
        if (mounted) setState(() => _challengeCount = n);
      } catch (_) {}
    }
    final letters = widget.countLetters;
    if (letters != null) {
      try {
        final n = await letters();
        if (mounted) setState(() => _letterCount = n);
      } catch (_) {}
    }
  }

  Future<void> _openChallenges() async {
    final load = widget.loadChallenges;
    if (load == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ChallengeHistoryScreen(load: load, onOpen: widget.onOpenChallenge),
    ));
    await _loadCounts();
  }

  Future<void> _openLetters() async {
    await widget.onOpenLetters?.call();
    await _loadCounts();
  }

  Future<void> _remove(Future<void> Function() action) async {
    if (_deleting) return;
    setState(() => _deleting = true);
    try {
      await action();
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('삭제하지 못했어요. 다시 시도해 주세요')),
        );
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _deleteOne(MissionRecord record) async {
    final ok = await _confirm(
      title: '이 기록을 삭제할까요?',
      message: '삭제하면 되돌릴 수 없어요.',
      confirmLabel: '삭제',
    );
    if (!ok) return;
    await _remove(() => widget.repository.delete(record.id));
  }

  Future<void> _deleteAll() async {
    final ok = await _confirm(
      title: '모든 기록을 삭제할까요?',
      message: '이 기기에 저장된 기록이 모두 지워지며 되돌릴 수 없어요.',
      confirmLabel: '전체 삭제',
    );
    if (!ok) return;
    await _remove(widget.repository.deleteAll);
  }

  void _moveMonth(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
  }

  /// 종류별로 모아 보기: 갈래·수행 방식 중 하나를 고른다.
  Future<void> _pickFilter() async {
    final picked = await showModalBottomSheet<_RecordFilter>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('종류별로 모아 보기', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final f in _RecordFilter.all)
                    ActionChip(
                      key: ValueKey('filter-${f.label}'),
                      label: Text(f.label),
                      onPressed: () => Navigator.of(ctx).pop(f),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _filter = picked);
  }

  @override
  Widget build(BuildContext context) {
    final records = _records;
    return Scaffold(
      backgroundColor: JdColors.ocean ? Colors.transparent : null,
      appBar: AppBar(
        backgroundColor: JdColors.ocean ? Colors.transparent : null,
        toolbarHeight: 64,
        titleTextStyle: jdTabTitle,
        title: const Text('내 기록'),
        actions: [
          if (records != null && records.isNotEmpty)
            PopupMenuButton<String>(
              key: const Key('recordsMenu'),
              tooltip: '더보기',
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (v) => v == 'filter' ? _pickFilter() : _deleteAll(),
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'filter', child: Text('종류별로 모아 보기')),
                PopupMenuItem(
                  value: 'deleteAll',
                  enabled: !_deleting,
                  child: Text('기록 전체 삭제', style: TextStyle(color: Colors.red.shade700)),
                ),
              ],
            ),
        ],
      ),
      body: _loadFailed
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('기록을 불러오지 못했어요'),
              TextButton(onPressed: _load, child: const Text('다시 불러오기')),
            ]))
          : records == null
              ? const Center(child: CircularProgressIndicator())
              : _filter != null
                  ? _filtered(records, _filter!)
                  : _diary(records),
    );
  }

  /// 기준에 맞는 기록을 날짜별로 모아 보여 준다.
  Widget _filtered(List<MissionRecord> records, _RecordFilter filter) {
    final list = [for (final r in records) if (filter.test(r)) r];
    final byDay = recordsByDay(list);
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Row(
          children: [
            Text('${filter.label} · ${list.length}개', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const Spacer(),
            TextButton.icon(
              key: const Key('backToCalendar'),
              onPressed: () => setState(() => _filter = null),
              icon: const Icon(Icons.calendar_month_outlined, size: 18),
              label: const Text('달력으로'),
            ),
          ],
        ),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('아직 이런 기록이 없어요.', style: TextStyle(color: JdColors.subtle)),
          ),
        for (final d in days) ...[
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 2),
            child: Text('${d.month}월 ${d.day}일 (${_dowNames[d.weekday % 7]})',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: JdColors.subtle)),
          ),
          for (final r in byDay[d]!) _RecordTile(record: r, onDelete: _deleting ? null : () => _deleteOne(r)),
        ],
      ],
    );
  }

  Widget _diary(List<MissionRecord> records) {
    final byDay = recordsByDay(records);
    final today = dayOf(DateTime.now());
    final monthRecords = [
      for (final r in records)
        if (dayOf(r.completedAt).year == _month.year && dayOf(r.completedAt).month == _month.month) r
    ];
    final dayRecords = byDay[_selected] ?? const <MissionRecord>[];
    final photos = records.where((r) => r.hasPhoto).length;
    final kinds = records.map((r) => r.missionId).toSet().length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      children: [
        if (records.isEmpty) ...[
          AppCard(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                if (JdColors.ocean)
                  const SizedBox(width: 64, height: 64, child: FittedBox(child: SeaCrabReader()))
                else
                  Icon(Icons.auto_stories_outlined, size: 40, color: JdColors.wood),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('아직 기록이 없어요', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text('미션을 하나 마치면 여기에 하루하루가 쌓여요.', style: TextStyle(fontSize: 13, color: JdColors.subtle)),
                      const SizedBox(height: 10),
                      SkinPrimaryButton(
                        onPressed: widget.onPickMission ?? () => Navigator.of(context).pop(),
                        label: '미션 고르기',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        // 이번 달 요약
        Row(
          children: [
            const SizedBox(width: 4),
            Text('${_month.year}년 ${_month.month}월', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const Spacer(),
            IconButton(tooltip: '이전 달', onPressed: () => _moveMonth(-1), icon: const Icon(Icons.chevron_left)),
            IconButton(tooltip: '다음 달', onPressed: () => _moveMonth(1), icon: const Icon(Icons.chevron_right)),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          key: const Key('monthSummary'),
          children: [
            _Stat(icon: Icons.check_circle_outline_rounded, label: '완료한 미션', value: '${monthRecords.length}개'),
            const SizedBox(width: 8),
            _Stat(
                icon: Icons.event_available_outlined,
                label: '미션한 날',
                value: '${monthRecords.map((r) => dayOf(r.completedAt)).toSet().length}일'),
            const SizedBox(width: 8),
            _Stat(
                icon: Icons.photo_outlined,
                label: '남긴 사진',
                value: '${monthRecords.where((r) => r.hasPhoto).length}장'),
          ],
        ),
        const SizedBox(height: 12),
        AppCard(
          padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
          child: _MonthGrid(
            month: _month,
            today: today,
            selected: _selected,
            byDay: byDay,
            onSelect: (day) => setState(() => _selected = day),
          ),
        ),
        const SizedBox(height: 20),
        // 고른 날의 기록
        Row(
          children: [
            Text('${_selected.month}월 ${_selected.day}일 (${_dowNames[_selected.weekday % 7]})',
                key: const Key('selectedDay'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(width: 8),
            if (dayRecords.isNotEmpty)
              Text('${dayRecords.length}개', style: TextStyle(fontSize: 13, color: JdColors.subtle)),
          ],
        ),
        const SizedBox(height: 6),
        if (dayRecords.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text(
                _selected.isAfter(today) ? '아직 오지 않은 날이에요.' : '이날 남긴 기록이 없어요.',
                style: TextStyle(color: JdColors.subtle)),
          )
        else
          AppCard(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
            child: Column(
              children: [
                for (final (i, r) in dayRecords.indexed) ...[
                  if (i > 0) Divider(height: 1, color: JdColors.line),
                  _RecordTile(record: r, onDelete: _deleting ? null : () => _deleteOne(r)),
                ],
              ],
            ),
          ),
        const SizedBox(height: 24),
        // 보관함
        const Text('기록 보관함', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.45,
          children: [
            _ArchiveTile(
              key: const Key('openAlbum'),
              icon: Icons.photo_library_outlined,
              title: '사진 앨범',
              note: '미션에서 남긴 사진',
              count: '$photos장',
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => PhotoAlbumScreen(records: records))),
            ),
            _ArchiveTile(
              key: const Key('openDex'),
              icon: Icons.auto_stories_outlined,
              title: '미션 도감',
              note: '해 본 미션 모아 보기',
              count: '$kinds종',
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => MissionDexScreen(records: records))),
            ),
            _ArchiveTile(
              key: const Key('openLetters'),
              icon: Icons.mail_outline_rounded,
              title: '편지함',
              note: '미래의 나에게 쓴 편지',
              count: _letterCount == null ? null : '$_letterCount통',
              onTap: widget.onOpenLetters == null ? null : _openLetters,
            ),
            _ArchiveTile(
              key: const Key('openChallenges'),
              icon: Icons.groups_outlined,
              title: '챌린지 기록',
              note: widget.loadChallenges == null ? '로그인하면 볼 수 있어요' : '친구와 함께한 챌린지',
              count: _challengeCount == null ? null : '$_challengeCount개',
              onTap: widget.loadChallenges == null ? null : _openChallenges,
            ),
          ],
        ),
      ],
    );
  }
}

const _dowNames = ['일', '월', '화', '수', '목', '금', '토'];

String _md(DateTime t) => '${t.year}.${t.month}.${t.day}';

/// 보관함 칸: 아이콘, 이름, 한 줄 설명, 실제 개수.
class _ArchiveTile extends StatelessWidget {
  const _ArchiveTile({super.key, required this.icon, required this.title, required this.note, this.count, this.onTap});

  final IconData icon;
  final String title;
  final String note;
  final String? count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    return Material(
      color: JdColors.cream,
      shape: JdShapes.card,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Opacity(
            opacity: off ? 0.55 : 1,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: JdColors.paperDeep, borderRadius: BorderRadius.circular(10)),
                      child: Icon(icon, size: 19, color: JdColors.woodText),
                    ),
                    const Spacer(),
                    if (count != null)
                      Text(count!, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  ],
                ),
                const Spacer(),
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(note,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: JdColors.subtle)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 내가 참여한 모든 챌린지. 누르면 방 화면에서 진행도·단톡방·인증을 다시 볼 수 있다.
class ChallengeHistoryScreen extends StatefulWidget {
  const ChallengeHistoryScreen({super.key, required this.load, this.onOpen});

  final Future<List<ChallengeHistory>> Function() load;
  final Future<void> Function(String roomId)? onOpen;

  @override
  State<ChallengeHistoryScreen> createState() => _ChallengeHistoryScreenState();
}

class _ChallengeHistoryScreenState extends State<ChallengeHistoryScreen> {
  List<ChallengeHistory>? _list;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final list = await widget.load();
      if (mounted) setState(() => _list = list);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _open(ChallengeHistory c) async {
    await widget.onOpen?.call(c.id);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final Widget body;
    if (_failed) {
      body = Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('챌린지 기록을 불러오지 못했어요'),
        TextButton(onPressed: _load, child: const Text('다시 불러오기')),
      ]));
    } else if (list == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (list.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (JdColors.ocean) ...[const SeaEmptyArt(), const SizedBox(height: 16)],
              Text('아직 함께한 챌린지가 없어요.\n챌린지 탭에서 친구와 시작해 보세요.',
                  textAlign: TextAlign.center, style: TextStyle(color: JdColors.subtle)),
            ],
          ),
        ),
      );
    } else {
      final now = DateTime.now();
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            for (final c in list) _ChallengeTile(item: c, now: now, onTap: () => _open(c)),
          ],
        ),
      );
    }
    return Scaffold(appBar: AppBar(title: const Text('챌린지 기록')), body: body);
  }
}

/// 챌린지 기록 한 줄: 이름·회차·기간·결과.
class _ChallengeTile extends StatelessWidget {
  const _ChallengeTile({required this.item, required this.now, required this.onTap});

  final ChallengeHistory item;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = item;
    final status = c.statusAt(now);
    final goal = c.goal;
    final String state = switch (status) {
      RoomStatus.recruiting => '친구 모집 중',
      RoomStatus.scheduled => '시작 예정',
      RoomStatus.active => '진행 중',
      RoomStatus.finished => c.goalReachedAt != null ? '목표 달성' : '끝남',
      RoomStatus.cancelled => '취소됨',
      RoomStatus.expired => '모집 끝남',
    };
    final period = c.startsAt == null || c.endsAt == null
        ? '${c.memberCount}명'
        : '${_md(c.startsAt!.toLocal())} ~ ${_md(c.endsAt!.toLocal().subtract(const Duration(days: 1)))} · ${c.memberCount}명';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        customBorder: JdShapes.card,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(challengeIcon(c.kind), color: JdColors.together),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${c.round > 1 ? '${c.round}회차 · ' : ''}${c.challengeName}',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(period, style: TextStyle(fontSize: 12, color: JdColors.faint)),
                    if (goal != null && goal > 0) ...[
                      const SizedBox(height: 8),
                      SoftBar(value: c.earned / goal, color: JdColors.together),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(state,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: status == RoomStatus.finished && c.goalReachedAt != null
                              ? JdColors.leaf
                              : JdColors.subtle)),
                  if (goal != null && goal > 0)
                    Text('${c.earned}/$goal회', style: TextStyle(fontSize: 12, color: JdColors.faint)),
                ],
              ),
              Icon(Icons.chevron_right, color: JdColors.faint),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: ShapeDecoration(color: JdColors.cream, shape: JdShapes.soft),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: JdColors.woodText),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(label,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: JdColors.subtle)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }
}

/// 달력 칸 색: 한 미션 수가 많을수록 진하게. 아무것도 안 한 날은 바탕색 그대로(실패 표시 없음).
Color _heat(int count) {
  if (count <= 0) return JdColors.paperDeep;
  const levels = [0.3, 0.55, 0.8, 1.0];
  final t = levels[(count - 1).clamp(0, levels.length - 1)];
  return Color.lerp(JdColors.paperDeep, JdColors.wood, t)!;
}

/// 일요일부터 시작하는 월 달력. 날짜 칸은 작은 모서리의 사각형이고, 한 미션이 많을수록 진하다.
class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.today,
    required this.selected,
    required this.byDay,
    required this.onSelect,
  });

  final DateTime month;
  final DateTime today;
  final DateTime selected;
  final Map<DateTime, List<MissionRecord>> byDay;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final lead = DateTime(month.year, month.month, 1).weekday % 7;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final cells = <Widget>[
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var d = 1; d <= days; d++) _cell(DateTime(month.year, month.month, d)),
    ];
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox.shrink());
    }
    return Column(
      children: [
        Row(children: [
          for (final w in _dowNames)
            Expanded(child: Center(child: Text(w, style: TextStyle(fontSize: 12, color: JdColors.faint)))),
        ]),
        const SizedBox(height: 6),
        for (var row = 0; row < cells.length ~/ 7; row++)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [for (final c in cells.sublist(row * 7, row * 7 + 7)) Expanded(child: c)]),
          ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text('적게', style: TextStyle(fontSize: 11, color: JdColors.faint)),
            const SizedBox(width: 4),
            for (var n = 1; n <= 4; n++)
              Container(
                width: 12,
                height: 12,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(color: _heat(n), borderRadius: BorderRadius.circular(3)),
              ),
            const SizedBox(width: 4),
            Text('많이', style: TextStyle(fontSize: 11, color: JdColors.faint)),
            const SizedBox(width: 4),
          ],
        ),
      ],
    );
  }

  Widget _cell(DateTime day) {
    final count = (byDay[day] ?? const <MissionRecord>[]).length;
    final isToday = day == today;
    final isSelected = day == selected;
    final future = day.isAfter(today);
    final bg = future ? JdColors.paper : _heat(count);
    final dark = count >= 3 && !future;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: AspectRatio(
        aspectRatio: 1,
        child: Material(
          key: ValueKey('day-${day.day}'),
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: isSelected
                ? BorderSide(color: JdColors.ink, width: 2)
                : isToday
                    ? BorderSide(color: JdColors.woodText, width: 1.5)
                    : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onSelect(day),
            child: Stack(
              children: [
                Center(
                  child: Text('${day.day}',
                      style: TextStyle(
                        fontSize: 12,
                        color: dark ? Colors.white : (future ? JdColors.faint : JdColors.ink),
                        fontWeight: isToday || isSelected ? FontWeight.w800 : FontWeight.w500,
                      )),
                ),
                if (isToday)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 3,
                    child: Center(
                      child: Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(color: dark ? Colors.white : JdColors.woodText, shape: BoxShape.circle),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 기록을 나눠 보는 기준: 갈래 또는 수행 방식.
class _RecordFilter {
  const _RecordFilter(this.label, this.test);
  final String label;
  final bool Function(MissionRecord) test;

  static final all = [
    for (final c in MissionCategory.values) _RecordFilter(c.label, (r) => recordCategory(r) == c),
    _RecordFilter('사진', (r) => r.hasPhoto),
    _RecordFilter('타이머', (r) => recordProof(r) == ProofType.timer),
    _RecordFilter('산책', (r) => recordProof(r) == ProofType.walk),
    _RecordFilter('전후 비교', (r) => recordProof(r) == ProofType.beforeAfter),
    _RecordFilter('감정·글', (r) => recordProof(r) == ProofType.journal),
    _RecordFilter('편지', (r) => recordProof(r) == ProofType.letter),
    _RecordFilter('특별', (r) => missionById(r.missionId)?.special ?? false),
  ];
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({required this.record, required this.onDelete});

  final MissionRecord record;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final time = record.completedAt.toLocal();
    final title = recordTitle(record);
    final category = recordCategory(record);
    // 인증 종류와 결과(시간·거리 등). 아직 도착하지 않은 편지는 내용 없이 도착 예정일만.
    final arrives = DateTime.tryParse('${record.data['arrivesAt'] ?? ''}');
    final isLetter = record.data['letterId'] != null;
    final sealed = isLetter && arrives != null && DateTime.now().isBefore(arrives);
    final facts = [
      recordProof(record).label,
      if (sealed) '봉인됨 · ${arrives.month}월 ${arrives.day}일 도착 예정' else ...recordFacts(record),
    ];
    return InkWell(
      onTap: () => showRecordDetail(context, record),
      customBorder: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              if (record.hasPhoto)
                Semantics(
                  label: '사진 크게 보기',
                  child: ClipPath(
                    key: ValueKey('recordPhoto-${record.id}'),
                    clipper: const ShapeBorderClipper(shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10)))),
                    child: Image.memory(base64Decode(record.photo!),
                        width: 48, height: 48, fit: BoxFit.cover, gaplessPlayback: true,
                        errorBuilder: (_, __, ___) => const CheckSquare(checked: true)),
                  ),
                )
              else
                Container(
                  width: 48,
                  height: 48,
                  decoration: ShapeDecoration(
                    color: category.color.withValues(alpha: 0.16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: category.color, width: 1)),
                  ),
                  child: Center(
                    child: emotionEmoji(record.emotion) != null
                        ? Text(emotionEmoji(record.emotion)!, style: const TextStyle(fontSize: 22))
                        : Icon(missionById(record.missionId)?.icon ?? Icons.check_rounded,
                            size: 22, color: Color.lerp(category.color, Colors.black, 0.35)),
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
                    Text(facts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: JdColors.woodText)),
                    if (record.memo.isNotEmpty && record.data['letterId'] == null)
                      Text(record.memo,
                          maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: JdColors.faint)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                      style: TextStyle(fontSize: 12, color: JdColors.faint)),
                  if (record.coins > 0) RewardTag(coins: record.coins),
                ],
              ),
              IconButton(
                tooltip: '삭제',
                icon: const Icon(Icons.delete_outline, size: 20),
                color: JdColors.faint,
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 기록 하나를 크게 본다: 사진(전후), 미션 이름, 시각, 결과, 메모.
/// [asSheet]이면 화면 아래에서 올라오는 판으로 연다 (홈에서 쓴다).
Future<void> showRecordDetail(BuildContext context, MissionRecord record, {bool asSheet = false}) {
  final t = record.completedAt.toLocal();
  final facts = recordFacts(record);
  final isLetter = record.data['letterId'] != null;
  Widget body(BuildContext ctx) => SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (record.hasBefore && record.hasPhoto)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: BeforeAfterPair(before: record.beforePhoto!, after: record.photo!),
              )
            else if (record.hasPhoto)
              InteractiveViewer(
                maxScale: 4,
                child: Image.memory(base64Decode(record.photo!),
                    key: const Key('recordPhotoLarge'),
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (_, __, ___) => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('사진을 불러오지 못했어요', textAlign: TextAlign.center),
                        )),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CategoryBadge(category: recordCategory(record), small: true),
                        const SizedBox(height: 4),
                        Text(recordTitle(record), style: gameText(size: 16)),
                        const SizedBox(height: 2),
                        Text('${t.year}.${t.month}.${t.day} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
                            style: TextStyle(fontSize: 12, color: JdColors.faint)),
                        if (facts.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(facts.join(' · '), style: TextStyle(fontSize: 13, color: JdColors.woodText)),
                        ],
                        if (isLetter) ...[
                          const SizedBox(height: 8),
                          Text('편지 내용은 봉인돼 있어요. 도착하면 편지함에서 열어 볼 수 있어요.',
                              style: TextStyle(fontSize: 13, color: JdColors.subtle)),
                        ] else if (record.memo.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(record.memo, style: TextStyle(fontSize: 14, color: JdColors.ink)),
                        ],
                      ],
                    ),
                  ),
                  if (!asSheet)
                    IconButton(
                      tooltip: '닫기',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(ctx).pop(),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
  if (asSheet) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
          child: body(ctx),
        ),
      ),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: body(ctx),
    ),
  );
}
