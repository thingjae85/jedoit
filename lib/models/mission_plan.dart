import 'dart:math' as math;

import 'mission.dart';
import 'mission_record.dart';

/// 오늘의 미션 한 칸.
class PlanSlot {
  const PlanSlot({required this.missionId, this.level, this.source = SlotSource.recommended, this.group});

  final String missionId;

  /// 고른 난이도. null이면 컨디션에 맞춘 기본값.
  final int? level;

  final SlotSource source;

  /// 추천 칸이 어느 갈래 몫인지. 교체할 때 같은 갈래에서 다시 고른다.
  final SlotGroup? group;

  PlanSlot copyWith({String? missionId, int? level, bool clearLevel = false}) => PlanSlot(
        missionId: missionId ?? this.missionId,
        level: clearLevel ? null : (level ?? this.level),
        source: source,
        group: group,
      );

  Map<String, dynamic> toJson() => {
        'm': missionId,
        if (level != null) 'l': level,
        's': source.name,
        if (group != null) 'g': group!.name,
      };

  factory PlanSlot.fromJson(Map<String, dynamic> j) => PlanSlot(
        missionId: j['m'] as String,
        level: (j['l'] as num?)?.toInt(),
        source: SlotSource.values.firstWhere((s) => s.name == j['s'], orElse: () => SlotSource.added),
        group: SlotGroup.values.where((g) => g.name == j['g']).firstOrNull,
      );
}

enum SlotSource {
  /// 그날 추천된 3개.
  recommended,

  /// 내가 목록에서 골라 더한 것.
  added,

  /// 반복 설정해 둔 내 미션이 그날 자동으로 들어온 것.
  mine,
}

/// 추천 칸의 몫: 일상 하나, 성장 하나, 발견·기록 중 하나.
enum SlotGroup {
  daily([MissionCategory.daily]),
  growth([MissionCategory.growth]),
  discoveryOrJournal([MissionCategory.discovery, MissionCategory.journal]);

  const SlotGroup(this.categories);
  final List<MissionCategory> categories;
}

/// 하루치 오늘의 미션. 그날 처음 열 때 만들어 저장하고, 다시 열어도 그대로 쓴다.
class DailyPlan {
  const DailyPlan({required this.day, required this.slots, this.condition, this.swapped = const []});

  /// yyyy-mm-dd
  final String day;
  final List<PlanSlot> slots;
  final Condition? condition;

  /// 오늘 교체해서 뺀 미션. 다시 추천하지 않는다.
  final List<String> swapped;

  bool isFor(DateTime d) => day == missionDayKey(d);
  bool get full => slots.length >= kMaxActiveMissions;
  bool contains(String missionId) => slots.any((s) => s.missionId == missionId);

  DailyPlan copyWith({List<PlanSlot>? slots, Condition? condition, bool clearCondition = false, List<String>? swapped}) =>
      DailyPlan(
        day: day,
        slots: slots ?? this.slots,
        condition: clearCondition ? null : (condition ?? this.condition),
        swapped: swapped ?? this.swapped,
      );

  /// 칸의 난이도: 직접 고른 값, 없으면 컨디션에 맞춘 값.
  int levelOf(PlanSlot slot) => slot.level ?? (condition ?? Condition.normal).defaultLevel;

  Map<String, dynamic> toJson() => {
        'day': day,
        'slots': [for (final s in slots) s.toJson()],
        if (condition != null) 'condition': condition!.name,
        if (swapped.isNotEmpty) 'swapped': swapped,
      };

  factory DailyPlan.fromJson(Map<String, dynamic> j) => DailyPlan(
        day: j['day'] as String,
        slots: [for (final s in (j['slots'] as List)) PlanSlot.fromJson(s as Map<String, dynamic>)],
        condition: Condition.byName(j['condition'] as String?),
        swapped: [for (final s in (j['swapped'] as List? ?? const [])) s as String],
      );
}

/// 추천에 쓰는 내 습관: 갈래별 완료 수, 미션별 교체 수, 최근 추천된 미션.
class MissionStats {
  const MissionStats({this.done = const {}, this.swappedOut = const {}, this.recentShown = const []});

  /// 갈래 이름 → 완료 수.
  final Map<String, int> done;

  /// 미션 id → 교체해서 뺀 횟수.
  final Map<String, int> swappedOut;

  /// 최근 며칠 동안 추천된 미션 (yyyy-mm-dd|id), 오래된 것부터.
  final List<String> recentShown;

  static const keepShown = 30;

  MissionStats completed(MissionCategory c) =>
      MissionStats(done: {...done, c.name: (done[c.name] ?? 0) + 1}, swappedOut: swappedOut, recentShown: recentShown);

  MissionStats swapped(String id) =>
      MissionStats(done: done, swappedOut: {...swappedOut, id: (swappedOut[id] ?? 0) + 1}, recentShown: recentShown);

  MissionStats shown(String day, Iterable<String> ids) {
    final list = [...recentShown, for (final id in ids) '$day|$id'];
    return MissionStats(
        done: done, swappedOut: swappedOut, recentShown: list.sublist(math.max(0, list.length - keepShown)));
  }

  /// [day] 이전 [days]일 안에 추천된 미션 id.
  Set<String> shownWithin(DateTime day, int days) {
    final from = missionDayKey(day.subtract(Duration(days: days)));
    final today = missionDayKey(day);
    return {
      for (final e in recentShown)
        if (e.split('|').first.compareTo(from) >= 0 && e.split('|').first.compareTo(today) < 0) e.split('|').last
    };
  }

  Map<String, dynamic> toJson() => {'done': done, 'swappedOut': swappedOut, 'recentShown': recentShown};

  factory MissionStats.fromJson(Map<String, dynamic> j) => MissionStats(
        done: {for (final e in (j['done'] as Map? ?? const {}).entries) e.key as String: (e.value as num).toInt()},
        swappedOut: {
          for (final e in (j['swappedOut'] as Map? ?? const {}).entries) e.key as String: (e.value as num).toInt()
        },
        recentShown: [for (final s in (j['recentShown'] as List? ?? const [])) s as String],
      );
}

/// 규칙으로 오늘의 미션을 고른다. 같은 입력이면 같은 결과가 나온다.
///
/// - 일상 1, 성장 1, 발견·기록 1.
/// - 최근 3일 안에 한 미션, 어제·그제 추천된 미션은 피한다.
/// - 컨디션이 낮으면 가벼운 미션, 활기차면 움직이는 미션을 먼저.
/// - 자주 끝내는 갈래는 조금 더, 자주 교체한 미션은 덜 나온다.
/// - 특별 미션은 가끔만, 이틀 연속으로는 나오지 않는다.
class MissionRecommender {
  const MissionRecommender({this.catalog = kMissionCatalog});

  final List<Mission> catalog;

  DailyPlan build({
    required DateTime day,
    Condition? condition,
    required List<MissionRecord> records,
    List<Mission> mine = const [],
    MissionStats stats = const MissionStats(),
    List<Mission>? fixed,
  }) {
    final key = missionDayKey(day);
    final slots = <PlanSlot>[];
    if (fixed != null) {
      for (var i = 0; i < fixed.length && i < kDailyMissionCount; i++) {
        slots.add(PlanSlot(missionId: fixed[i].id, group: SlotGroup.values[i]));
      }
    } else {
      for (final g in SlotGroup.values) {
        final m = pick(
          group: g,
          day: day,
          condition: condition,
          records: records,
          stats: stats,
          exclude: {for (final s in slots) s.missionId},
          salt: g.index,
        );
        if (m != null) slots.add(PlanSlot(missionId: m.id, group: g));
      }
    }
    // 반복 설정한 내 미션이 그날 자동으로 들어온다 (남은 칸까지만).
    for (final m in mine) {
      if (slots.length >= kMaxActiveMissions) break;
      if (m.repeat?.dueOn(day) ?? true) {
        slots.add(PlanSlot(missionId: m.id, source: SlotSource.mine));
      }
    }
    return DailyPlan(day: key, slots: slots, condition: condition);
  }

  /// 한 칸에 들어갈 미션 하나. 고를 게 없으면 null.
  Mission? pick({
    required SlotGroup group,
    required DateTime day,
    Condition? condition,
    required List<MissionRecord> records,
    MissionStats stats = const MissionStats(),
    Set<String> exclude = const {},
    int salt = 0,
  }) {
    final recentDone = <String>{
      for (final r in records)
        if (!r.completedAt.isBefore(day.subtract(const Duration(days: 3))) && !sameDay(r.completedAt, day)) r.missionId
    };
    final recentShown = stats.shownWithin(day, 2);
    final specialLately = stats.shownWithin(day, 2).any((id) => catalog.any((m) => m.id == id && m.special));

    final pool = [
      for (final m in catalog)
        if (m.recommend && group.categories.contains(m.category) && !exclude.contains(m.id)) m
    ];
    if (pool.isEmpty) return null;

    // 컨디션에 너무 버거운 미션은 뺀다. 다 빠지면 원래 목록으로.
    final maxEffort = switch (condition) { Condition.tired => 1, Condition.lively => 3, _ => 2 };
    var candidates = [for (final m in pool) if (m.effort <= maxEffort) m];
    if (candidates.isEmpty) candidates = pool;

    final total = stats.done.values.fold(0, (a, b) => a + b);
    final rng = math.Random(dayNumber(day) * 7919 + salt * 104729 + exclude.length * 31);
    Mission? best;
    var bestScore = double.negativeInfinity;
    for (final m in candidates) {
      var score = rng.nextDouble();
      if (recentDone.contains(m.id)) score -= 2;
      if (recentShown.contains(m.id)) score -= 1;
      if (m.special) score -= specialLately ? 5 : 0.6;
      score -= 0.4 * (stats.swappedOut[m.id] ?? 0).clamp(0, 4);
      if (total >= 5) score += 0.5 * (stats.done[m.category.name] ?? 0) / total;
      if (condition == Condition.lively && m.effort >= 2) score += 0.4;
      if (condition == Condition.tired && m.minutes <= 3) score += 0.4;
      if (score > bestScore) {
        bestScore = score;
        best = m;
      }
    }
    return best;
  }
}
