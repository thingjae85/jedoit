import 'package:flutter/material.dart';

import '../data/mission_catalog.dart';
import 'mission_record.dart';

export '../data/mission_catalog.dart';

/// 혼자 하는 미션의 네 갈래. 직접 만든 미션도 넷 중 하나를 고른다.
enum MissionCategory {
  daily('일상', Icons.wb_twilight_rounded, Color(0xFF5E9C6A)),
  growth('성장', Icons.trending_up_rounded, Color(0xFF4F7FB8)),
  discovery('발견', Icons.travel_explore_rounded, Color(0xFFCC8A3A)),
  journal('기록', Icons.edit_note_rounded, Color(0xFFB0698C));

  const MissionCategory(this.label, this.icon, this.color);
  final String label;
  final IconData icon;
  final Color color;

  static MissionCategory? byName(String? name) {
    for (final c in values) {
      if (c.name == name) return c;
    }
    return null;
  }
}

/// 미션을 어떻게 해내고 무엇을 남기는지.
enum ProofType {
  /// 버튼 하나로 끝. 사진·메모는 남기고 싶을 때만.
  quick('체크형 미션', Icons.check_circle_outline_rounded),

  /// 시작·멈춤·이어하기·끝내기. 실제로 한 시간을 남긴다.
  timer('타이머', Icons.timer_outlined),

  /// 사진(또는 짧은 글)이 곧 기록인 미션.
  photo('사진 기록', Icons.photo_camera_outlined),

  /// 하기 전·한 뒤 사진을 나란히 남긴다. 사진 없이도 끝낼 수 있다.
  beforeAfter('전후 비교', Icons.compare_rounded),

  /// 걸은 시간과 거리. 위치를 못 쓰면 직접 적는다. 경로는 저장하지 않는다.
  walk('산책 기록', Icons.directions_walk_rounded),

  /// 기분과 글. 글을 쓰는 것 자체가 미션이다.
  journal('글 기록', Icons.edit_outlined),

  /// 미래의 나에게 보내는 편지.
  letter('편지', Icons.mail_outline_rounded);

  const ProofType(this.label, this.icon);
  final String label;
  final IconData icon;

  /// 남길 내용이 곧 미션인지. 이런 미션은 사진이나 글 중 하나는 있어야 완료된다.
  bool get needsContent => this == photo || this == journal || this == letter;

  static ProofType? byName(String? name) {
    for (final p in values) {
      if (p.name == name) return p;
    }
    return null;
  }
}

/// 글 기록 미션에서 쓰는 입력 모양.
enum JournalStyle {
  /// 기분 하나 + 글.
  emotion,

  /// 글만.
  text,

  /// 노래 제목·가수 + 고른 이유.
  song,

  /// 지난 기록 하나를 꺼내 보고 한 줄.
  memory,

  /// 들리는 소리처럼 세 가지를 적는다.
  three,
}

/// 오늘의 컨디션. 고르지 않아도 된다.
enum Condition {
  tired('조금 지쳤어요', '😮‍💨'),
  normal('평범해요', '🙂'),
  lively('활기차요', '😆');

  const Condition(this.label, this.emoji);
  final String label;
  final String emoji;

  /// 이 컨디션에서 먼저 골라 둘 난이도 (0 작은 시작, 1 기본, 2 도전).
  int get defaultLevel => switch (this) { tired => 0, normal => 1, lively => 2 };

  static Condition? byName(String? name) {
    for (final c in values) {
      if (c.name == name) return c;
    }
    return null;
  }
}

/// 난이도 세 단계의 이름. 가장 쉬운 단계도 똑같이 완료로 인정한다.
const kLevelNames = ['작은 시작', '기본 목표', '도전 목표'];

/// 난이도별 추가 코인. 차이를 작게 둔다.
const kLevelBonus = [0, 2, 4];

/// 특별 미션을 마치면 받는 기록 보상.
const kSpecialBonus = 5;

/// 미션 하나의 목표. 난이도가 있는 미션은 세 개, 없는 미션은 하나.
class MissionGoal {
  const MissionGoal(this.label, {this.minutes, this.target, this.unit});

  /// 화면에 보일 목표 ("5페이지 읽기").
  final String label;

  /// 예상(또는 타이머 목표) 시간.
  final int? minutes;

  /// 목표 수치와 단위 (5, '페이지').
  final num? target;
  final String? unit;
}

/// 반복 방식. 직접 만든 미션에 쓴다.
class MissionRepeat {
  const MissionRepeat.daily()
      : kind = 'daily',
        weekdays = const {},
        onDay = null;
  const MissionRepeat.weekdays(this.weekdays)
      : kind = 'weekdays',
        onDay = null;
  const MissionRepeat.once(this.onDay)
      : kind = 'once',
        weekdays = const {};

  /// 'daily' | 'weekdays' | 'once'
  final String kind;

  /// 1(월)~7(일).
  final Set<int> weekdays;

  /// 일회성 미션의 날짜 (yyyy-mm-dd).
  final String? onDay;

  bool dueOn(DateTime day) => switch (kind) {
        'weekdays' => weekdays.contains(day.weekday),
        'once' => onDay == missionDayKey(day),
        _ => true,
      };

  /// 일회성 미션이 지나간 날이 됐는지.
  bool expiredOn(DateTime day) => kind == 'once' && onDay != null && onDay!.compareTo(missionDayKey(day)) < 0;

  String get label {
    switch (kind) {
      case 'weekdays':
        const names = ['월', '화', '수', '목', '금', '토', '일'];
        final sorted = weekdays.toList()..sort();
        if (sorted.length == 7) return '매일';
        return '매주 ${sorted.map((d) => names[d - 1]).join('·')}';
      case 'once':
        final p = onDay?.split('-');
        return p == null || p.length != 3 ? '한 번만' : '${int.parse(p[1])}/${int.parse(p[2])} 한 번';
      default:
        return '매일';
    }
  }

  Map<String, dynamic> toJson() => {
        'kind': kind,
        if (kind == 'weekdays') 'weekdays': weekdays.toList()..sort(),
        if (kind == 'once') 'onDay': onDay,
      };

  factory MissionRepeat.fromJson(Map<String, dynamic>? j) {
    switch (j?['kind']) {
      case 'weekdays':
        final days = {for (final d in (j!['weekdays'] as List? ?? const [])) (d as num).toInt()}
          ..removeWhere((d) => d < 1 || d > 7);
        return days.isEmpty ? const MissionRepeat.daily() : MissionRepeat.weekdays(days);
      case 'once':
        return MissionRepeat.once(j!['onDay'] as String?);
      default:
        return const MissionRepeat.daily();
    }
  }
}

/// 혼자 하는 미션 한 종류. 내용은 [kMissionCatalog]에 데이터로 모여 있고,
/// 화면은 [proof]만 보고 알맞은 수행 화면을 띄운다.
class Mission {
  const Mission({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.category,
    this.proof = ProofType.quick,
    this.goals = const [],
    this.minutes = 1,
    this.effort = 1,
    this.reward = 10,
    this.special = false,
    this.recommend = true,
    this.journal = JournalStyle.text,
    this.prompt,
    this.challengeReady = false,
    this.repeat,
  });

  /// 사용자가 직접 만든 미션.
  factory Mission.custom({
    required String id,
    required String title,
    MissionCategory category = MissionCategory.daily,
    ProofType proof = ProofType.quick,
    int minutes = 5,
    MissionRepeat repeat = const MissionRepeat.daily(),
  }) =>
      Mission(
        id: id,
        title: title,
        description: '내가 정한 미션이에요',
        icon: Icons.star_outline_rounded,
        category: category,
        proof: proof,
        minutes: minutes,
        goals: proof == ProofType.timer ? [MissionGoal('$minutes분', minutes: minutes)] : const [],
        recommend: false,
        repeat: repeat,
      );

  /// 고유 id. 기록은 이 id로 미션을 찾는다. 한 번 정한 id는 바꾸지 않는다.
  final String id;
  final String title;
  final String description;
  final IconData icon;
  final MissionCategory category;
  final ProofType proof;

  /// 난이도별 목표. 세 개면 작은 시작·기본·도전, 하나 이하면 단일 목표.
  final List<MissionGoal> goals;

  /// 기본 목표 기준 예상 시간(분).
  final int minutes;

  /// 힘이 드는 정도 1(가벼움)~3(활기찬 날에). 컨디션별 추천에 쓴다.
  final int effort;

  /// 기본 보상 코인.
  final int reward;

  /// 특별 미션(편지, 오늘의 색깔 등). 매일 나오지는 않고, 직접 골라 할 수 있다.
  final bool special;

  /// false면 추천에 나오지 않는다 (예전 기록을 읽기 위해 남겨 둔 미션, 직접 만든 미션).
  final bool recommend;

  final JournalStyle journal;

  /// 글 기록 칸의 안내 문구.
  final String? prompt;

  /// 지인과 함께하는 3일 챌린지로 전환 가능한 미션인지.
  final bool challengeReady;

  /// 직접 만든 미션의 반복 방식.
  final MissionRepeat? repeat;

  bool get isCustom => id.startsWith(customMissionPrefix);
  bool get hasLevels => goals.length >= 3;

  /// 예전 화면과 테스트가 쓰던 이름. 타이머 목표가 있으면 그 시간.
  int? get timerMinutes =>
      proof == ProofType.timer || proof == ProofType.walk ? goalAt(1)?.minutes ?? minutes : null;

  MissionGoal? goalAt(int level) {
    if (goals.isEmpty) return null;
    if (!hasLevels) return goals.first;
    return goals[level.clamp(0, goals.length - 1)];
  }

  /// 이 난이도로 했을 때의 예상 시간.
  int minutesAt(int level) => goalAt(level)?.minutes ?? minutes;

  /// 이 난이도로 마쳤을 때 받는 코인 (오늘 처음 마쳤을 때).
  int rewardAt(int level) => reward + (hasLevels ? kLevelBonus[level.clamp(0, 2)] : 0) + (special ? kSpecialBonus : 0);

  Mission copyWith({String? title, MissionCategory? category, ProofType? proof, int? minutes, MissionRepeat? repeat}) =>
      Mission.custom(
        id: id,
        title: title ?? this.title,
        category: category ?? this.category,
        proof: proof ?? this.proof,
        minutes: minutes ?? this.minutes,
        repeat: repeat ?? this.repeat ?? const MissionRepeat.daily(),
      );

  Map<String, dynamic> toCustomJson() => {
        'id': id,
        'title': title,
        'category': category.name,
        'proof': proof.name,
        'minutes': minutes,
        'repeat': (repeat ?? const MissionRepeat.daily()).toJson(),
      };

  /// 예전 형식({id, title})도 읽는다: 매일 하는 바로 완료 미션.
  factory Mission.fromCustomJson(Map<String, dynamic> j) {
    final proof = ProofType.byName(j['proof'] as String?) ?? ProofType.quick;
    return Mission.custom(
      id: j['id'] as String,
      title: j['title'] as String,
      category: MissionCategory.byName(j['category'] as String?) ?? MissionCategory.daily,
      proof: kCustomProofs.contains(proof) ? proof : ProofType.quick,
      minutes: ((j['minutes'] as num?)?.toInt() ?? 5).clamp(1, 180),
      repeat: MissionRepeat.fromJson(j['repeat'] as Map<String, dynamic>?),
    );
  }
}

/// 직접 만들 때 고를 수 있는 수행 방식.
const kCustomProofs = [ProofType.quick, ProofType.timer, ProofType.photo, ProofType.journal];

/// 오늘의 미션: 추천 3개 + 내가 더한 것 2개까지.
const kDailyMissionCount = 3;
const kMaxActiveMissions = 5;

/// 사용자가 직접 만든 미션의 id 앞부분.
const customMissionPrefix = 'custom:';

/// 예전 홈에 날마다 돌아가며 나오던 기본 미션 목록 (추천에 나오는 일반 미션).
List<Mission> get kMissions => [for (final m in kMissionCatalog) if (!m.special && m.recommend) m];

/// 오늘의 발견. 주제에 맞는 걸 아무거나 찍으면 끝이다. 사진을 검사하지 않는다.
Mission get kDiscoveryMission => missionById('discovery')!;

/// 오늘의 발견 주제.
class DiscoveryTheme {
  const DiscoveryTheme(this.id, this.title, this.hint);
  final String id;
  final String title;
  final String hint;
}

/// 오늘의 색깔.
class DayColor {
  const DayColor(this.id, this.name, this.color, this.hint);
  final String id;
  final String name;
  final Color color;
  final String hint;
}

String missionDayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 2026-01-01부터 며칠째인지. 날마다 바뀌는 선택에 쓴다.
int dayNumber(DateTime day) =>
    DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(2026)).inDays;

int _wrap(int v, int n) => ((v % n) + n) % n;

/// 추천 없이 고정된 기본 미션 3개 (테스트·추천 실패 대비): 일상, 성장, 발견.
List<Mission> dailyMissions(DateTime day) {
  final n = dayNumber(day);
  List<Mission> of(MissionCategory c) =>
      [for (final m in kMissions) if (m.category == c && m.effort <= 2) m];
  final daily = of(MissionCategory.daily);
  final growth = of(MissionCategory.growth);
  return [
    daily[_wrap(n * 3 + 1, daily.length)],
    growth[_wrap(n, growth.length)],
    kDiscoveryMission,
  ];
}

/// 그날의 발견 주제. [rerolled]면 '다른 주제'를 한 번 누른 뒤의 주제.
DiscoveryTheme discoveryThemeFor(DateTime day, {bool rerolled = false}) {
  final n = dayNumber(day);
  return kDiscoveryThemes[_wrap(n * 7 + (rerolled ? 11 : 0), kDiscoveryThemes.length)];
}

DiscoveryTheme? discoveryThemeById(String? id) {
  for (final t in kDiscoveryThemes) {
    if (t.id == id) return t;
  }
  return null;
}

/// 그날의 색깔. 모두가 같은 날 같은 색을 찾는다.
DayColor dayColorFor(DateTime day) => kDayColors[_wrap(dayNumber(day) * 5 + 2, kDayColors.length)];

DayColor? dayColorById(String? id) {
  for (final c in kDayColors) {
    if (c.id == id) return c;
  }
  return null;
}

final Map<String, Mission> _byId = {for (final m in kMissionCatalog) m.id: m};

/// 카탈로그에서 찾는다. 직접 만든 미션은 null.
Mission? missionById(String id) => _byId[id];

/// 기록에 보여 줄 미션 이름.
String recordTitle(MissionRecord record) {
  if (record.missionId == 'discovery') {
    final theme = discoveryThemeById(record.theme);
    final base = missionById('discovery')!.title;
    return theme == null ? base : '$base · ${theme.title}';
  }
  if (record.missionId == 'today_color') {
    final c = dayColorById(record.theme);
    final base = missionById('today_color')!.title;
    return c == null ? base : '$base · ${c.name}';
  }
  return missionById(record.missionId)?.title ?? record.title ?? '내 미션';
}

/// 기록의 갈래. 예전 기록은 미션 id로 찾는다.
MissionCategory recordCategory(MissionRecord record) =>
    MissionCategory.byName(record.category) ?? missionById(record.missionId)?.category ?? MissionCategory.daily;

/// 기록의 수행 방식. 예전 기록은 미션 id로 찾는다.
ProofType recordProof(MissionRecord record) =>
    ProofType.byName(record.proof) ?? missionById(record.missionId)?.proof ?? ProofType.quick;
