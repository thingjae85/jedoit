import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/mission_plan.dart';

/// 진행 중인 타이머·산책. 앱을 닫거나 다른 화면에 다녀와도 시계 기준으로 이어서 잰다.
class MissionSession {
  const MissionSession({
    required this.missionId,
    required this.day,
    required this.startedAt,
    this.accumulated = Duration.zero,
    this.runningSince,
    this.meters = 0,
    this.level,
    this.beforePhoto,
  });

  final String missionId;

  /// 시작한 날 (yyyy-mm-dd). 날이 바뀌면 이어 하지 않는다.
  final String day;
  final DateTime startedAt;

  /// 멈추기 전까지 쌓인 시간.
  final Duration accumulated;

  /// 지금 재는 중이면 마지막으로 시작(또는 이어서 시작)한 시각.
  final DateTime? runningSince;

  /// 산책에서 지금까지 걸은 거리(m).
  final double meters;

  final int? level;

  /// 전후 비교 미션의 '하기 전' 사진 (base64). 찍고 나서 다른 화면에 다녀와도 남는다.
  final String? beforePhoto;

  bool get running => runningSince != null;

  Duration elapsed(DateTime now) {
    final since = runningSince;
    if (since == null) return accumulated;
    final extra = now.difference(since);
    return accumulated + (extra.isNegative ? Duration.zero : extra);
  }

  MissionSession pause(DateTime now) => _copy(accumulated: elapsed(now), runningSince: null, clearRunning: true);
  MissionSession resume(DateTime now) => _copy(runningSince: now);
  MissionSession withMeters(double m) => _copy(meters: m);
  MissionSession withLevel(int l) => _copy(level: l);
  MissionSession withBefore(String? photo) => _copy(beforePhoto: photo, clearBefore: photo == null);

  MissionSession _copy({
    Duration? accumulated,
    DateTime? runningSince,
    bool clearRunning = false,
    double? meters,
    int? level,
    String? beforePhoto,
    bool clearBefore = false,
  }) =>
      MissionSession(
        missionId: missionId,
        day: day,
        startedAt: startedAt,
        accumulated: accumulated ?? this.accumulated,
        runningSince: clearRunning ? null : (runningSince ?? this.runningSince),
        meters: meters ?? this.meters,
        level: level ?? this.level,
        beforePhoto: clearBefore ? null : (beforePhoto ?? this.beforePhoto),
      );

  Map<String, dynamic> toJson() => {
        'missionId': missionId,
        'day': day,
        'startedAt': startedAt.toIso8601String(),
        'acc': accumulated.inMilliseconds,
        if (runningSince != null) 'since': runningSince!.toIso8601String(),
        'meters': meters,
        if (level != null) 'level': level,
        if (beforePhoto != null) 'before': beforePhoto,
      };

  factory MissionSession.fromJson(Map<String, dynamic> j) => MissionSession(
        missionId: j['missionId'] as String,
        day: j['day'] as String,
        startedAt: DateTime.parse(j['startedAt'] as String),
        accumulated: Duration(milliseconds: (j['acc'] as num?)?.toInt() ?? 0),
        runningSince: j['since'] == null ? null : DateTime.parse(j['since'] as String),
        meters: (j['meters'] as num?)?.toDouble() ?? 0,
        level: (j['level'] as num?)?.toInt(),
        beforePhoto: j['before'] as String?,
      );
}

/// 오늘의 미션, 추천에 쓰는 습관, 진행 중인 타이머를 이 기기에 저장한다.
/// 깨진 값은 그 항목만 버리고 기본값으로 읽는다.
class MissionStore {
  static const planKey = 'jeoduit.missions.plan';
  static const statsKey = 'jeoduit.missions.stats';
  static const sessionPrefix = 'jeoduit.missions.session.';

  Future<DailyPlan?> loadPlan() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(planKey);
      if (raw == null) return null;
      return DailyPlan.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> savePlan(DailyPlan plan) async {
    await (await SharedPreferences.getInstance()).setString(planKey, jsonEncode(plan.toJson()));
  }

  Future<MissionStats> loadStats() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(statsKey);
      if (raw == null) return const MissionStats();
      return MissionStats.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const MissionStats();
    }
  }

  Future<void> saveStats(MissionStats stats) async {
    await (await SharedPreferences.getInstance()).setString(statsKey, jsonEncode(stats.toJson()));
  }

  Future<MissionSession?> loadSession(String missionId) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString('$sessionPrefix$missionId');
      if (raw == null) return null;
      return MissionSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSession(MissionSession session) async {
    await (await SharedPreferences.getInstance())
        .setString('$sessionPrefix${session.missionId}', jsonEncode(session.toJson()));
  }

  Future<void> clearSession(String missionId) async {
    await (await SharedPreferences.getInstance()).remove('$sessionPrefix$missionId');
  }

  /// 진행 중인 미션 id들 (홈에서 '진행 중' 표시).
  Future<Set<String>> runningSessions() async {
    final p = await SharedPreferences.getInstance();
    return {
      for (final k in p.getKeys())
        if (k.startsWith(sessionPrefix)) k.substring(sessionPrefix.length)
    };
  }
}
