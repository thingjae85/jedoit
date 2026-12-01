import 'dart:typed_data';

/// 방 상태. 서버의 room_status와 같은 값이다.
enum RoomStatus { recruiting, scheduled, active, finished, cancelled, expired }

/// 방장이 방을 만들 때 고르는 인증 방식. 서버 값은 [serverName].
enum CheckinMode {
  /// 다 한 뒤 사진 한 장 또는 5초 미만 동영상 + 한 줄
  result('result', '결과 인증', '다 한 뒤 사진이나 5초 미만 동영상에 한 줄을 붙여요'),

  /// 시작할 때 '전' 사진 + 한 줄, 끝나고 '후' 사진 + 한 줄
  beforeAfter('before_after', '전후 인증', '시작 전·끝난 뒤 사진을 한 줄씩 붙여 나란히 보여 줘요'),

  /// 사진 없이 '했어요' + 한 줄
  light('light', '가벼운 인증', '사진 없이 "했어요"와 한 줄만 남겨요');

  const CheckinMode(this.serverName, this.label, this.description);
  final String serverName;
  final String label;
  final String description;

  static CheckinMode fromServer(String? value) =>
      values.firstWhere((m) => m.serverName == value, orElse: () => result);
}

/// 챌린지 종류. 방장이 고르고, 이름은 바꿀 수 있다.
enum ChallengeKind {
  tidy('tidy', '정리', '책상 한 구역 정리'),
  reading('reading', '책 읽기', '책 10쪽 읽기'),
  study('study', '공부', '30분 공부하기'),
  exercise('exercise', '운동', '20분 운동하기'),
  custom('custom', '직접 만들기', '');

  const ChallengeKind(this.serverName, this.label, this.defaultTitle);
  final String serverName;
  final String label;
  final String defaultTitle;

  static ChallengeKind fromServer(String? value) =>
      values.firstWhere((k) => k.serverName == value, orElse: () => tidy);
}

/// 챌린지 기간 범위와 빠르게 더하는 버튼
/// 이 시각(한국 시간)부터는 시작 확정 때 '내일부터'를 먼저 권한다.
const lateStartHour = 18;

/// [now]에 시작을 확정할 때 '내일부터'를 권하는지 (한국 시간 기준).
bool suggestTomorrow(DateTime now) => now.toUtc().add(const Duration(hours: 9)).hour >= lateStartHour;

const minChallengeDays = 1;
const maxChallengeDays = 60;
const challengeDayAdds = [(3, '+3일'), (5, '+5일'), (7, '+7일'), (30, '+한 달')];

/// 받침에 맞는 목적격 조사: '독서' → '독서를', '책 10쪽 읽기' → '책 10쪽 읽기를'
String withObject(String word) {
  if (word.isEmpty) return word;
  final c = word.runes.last;
  if (c < 0xAC00 || c > 0xD7A3) return '$word를';
  return (c - 0xAC00) % 28 == 0 ? '$word를' : '$word을';
}

RoomStatus _status(String value) =>
    RoomStatus.values.firstWhere((s) => s.name == value, orElse: () => RoomStatus.expired);

/// 방 화면에 보여 줄 값. T·G·H는 서버가 계산한다.
class RoomSummary {
  const RoomSummary({
    required this.id,
    required this.status,
    required this.inviteCode,
    required this.isHost,
    required this.recruitExpiresAt,
    this.startsAt,
    this.endsAt,
    this.startCount,
    required this.activeCount,
    required this.totalElements,
    this.goal,
    required this.earned,
    required this.validCount,
    this.goalReachedAt,
    this.checkinMode = CheckinMode.result,
    this.kind = ChallengeKind.tidy,
    this.title = '책상 한 구역 정리',
    this.days = 3,
    this.captureOnly = false,
  });

  final String id;
  final RoomStatus status;
  final String inviteCode;
  final bool isHost;
  final DateTime recruitExpiresAt;
  final DateTime? startsAt;
  final DateTime? endsAt;

  /// 시작 인원 N0
  final int? startCount;

  /// 현재 참가 인원 A
  final int activeCount;

  /// 현재 진행도 칸 수 T = 기간×A + L
  final int totalElements;

  /// 공동 목표 G
  final int? goal;

  /// 쌓인 진행도(누적 획득 보상) H
  final int earned;

  /// 현재 유효 인증 수 C
  final int validCount;
  final DateTime? goalReachedAt;
  final CheckinMode checkinMode;

  /// 챌린지 종류·이름·기간
  final ChallengeKind kind;
  final String title;
  final int days;

  /// 휴대폰에서는 카메라로 바로 찍은 사진·영상만 받는 방
  final bool captureOnly;

  /// '5일 책 10쪽 읽기' 같은 짧은 이름
  String get challengeName => '$days일 $title';

  /// 예약된 방은 시작 시각이 지나면 진행 중으로 본다(서버는 첫 인증 때 바꾼다).
  RoomStatus statusAt(DateTime now) {
    if (status == RoomStatus.scheduled && startsAt != null && !now.isBefore(startsAt!)) {
      return now.isBefore(endsAt!) ? RoomStatus.active : RoomStatus.finished;
    }
    if (status == RoomStatus.active && endsAt != null && !now.isBefore(endsAt!)) {
      return RoomStatus.finished;
    }
    if (status == RoomStatus.recruiting && !now.isBefore(recruitExpiresAt)) {
      return RoomStatus.expired;
    }
    return status;
  }

  factory RoomSummary.fromJson(Map<String, dynamic> j) {
    DateTime? t(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return RoomSummary(
      id: j['id'] as String,
      status: _status(j['status'] as String),
      inviteCode: j['invite_code'] as String,
      isHost: j['is_host'] as bool,
      recruitExpiresAt: t('recruit_expires_at')!,
      startsAt: t('starts_at'),
      endsAt: t('ends_at'),
      startCount: j['n0'] as int?,
      activeCount: j['active_count'] as int,
      totalElements: j['total_elements'] as int,
      goal: j['goal'] as int?,
      earned: j['earned'] as int,
      validCount: j['valid_count'] as int,
      goalReachedAt: t('goal_reached_at'),
      checkinMode: CheckinMode.fromServer(j['checkin_mode'] as String?),
      kind: ChallengeKind.fromServer(j['category'] as String?),
      title: (j['title'] as String?) ?? '책상 한 구역 정리',
      days: (j['days'] as int?) ?? 3,
      captureOnly: (j['capture_only'] as bool?) ?? false,
    );
  }
}

class RoomMember {
  const RoomMember({
    required this.nickname,
    required this.nicknameNo,
    required this.isMe,
    required this.isHost,
    required this.checkins,
  });

  final String nickname;
  final int nicknameNo;
  final bool isMe;
  final bool isHost;
  final int checkins;

  /// 동명 닉네임은 방 안 구분 번호를 붙인다.
  String get displayName => nicknameNo > 1 ? '$nickname $nicknameNo' : nickname;

  factory RoomMember.fromJson(Map<String, dynamic> j) => RoomMember(
        nickname: j['nickname'] as String,
        nicknameNo: j['nickname_no'] as int,
        isMe: j['is_me'] as bool,
        isHost: j['is_host'] as bool,
        checkins: j['checkins'] as int,
      );
}

class InvitePreview {
  const InvitePreview({
    required this.status,
    required this.memberCount,
    required this.recruitExpiresAt,
    this.title,
    this.days = 3,
  });

  final RoomStatus status;
  final int memberCount;
  final DateTime recruitExpiresAt;
  final String? title;
  final int days;

  bool openAt(DateTime now) =>
      status == RoomStatus.recruiting && now.isBefore(recruitExpiresAt) && memberCount < 4;

  factory InvitePreview.fromJson(Map<String, dynamic> j) => InvitePreview(
        status: _status(j['status'] as String),
        memberCount: j['member_count'] as int,
        recruitExpiresAt: DateTime.parse(j['recruit_expires_at'] as String),
        title: j['title'] as String?,
        days: (j['days'] as int?) ?? 3,
      );
}

/// 내 날짜별 인증. 사진 삭제는 완료 체크·보상을 남기고, 인증 취소는 완료 체크를 무효로 한다.
class MyCheckin {
  const MyCheckin({required this.date, required this.valid, required this.hasPhoto, this.memo});

  final DateTime date;
  final bool valid;
  final bool hasPhoto;
  final String? memo;

  factory MyCheckin.fromJson(Map<String, dynamic> j) => MyCheckin(
        date: DateTime.parse(j['slot_date'] as String),
        valid: j['valid'] as bool,
        hasPhoto: j['has_photo'] as bool,
        memo: j['memo'] as String?,
      );
}

enum FeedMedia { photo, video, none }

/// 응원 리액션
enum Reaction {
  clap('clap', '👏'),
  fire('fire', '🔥');

  const Reaction(this.serverName, this.emoji);
  final String serverName;
  final String emoji;
}

/// 방 피드의 인증 카드 하나. 파일 주소는 서버가 잠깐 쓸 수 있게 발급한 주소다.
class FeedItem {
  const FeedItem({
    required this.nickname,
    required this.nicknameNo,
    required this.isMe,
    required this.date,
    required this.checkedAt,
    required this.media,
    this.mediaUrl,
    this.note,
    this.beforeUrl,
    this.beforeNote,
    this.claps = 0,
    this.fires = 0,
    this.myClap = false,
    this.myFire = false,
    this.videoSound = false,
    this.beforeAt,
    this.changePct,
    this.placeName,
    this.togetherWith = const [],
  });

  final String nickname;
  final int nicknameNo;
  final bool isMe;
  final DateTime date;
  final DateTime checkedAt;
  final FeedMedia media;
  final String? mediaUrl;
  final String? note;
  final String? beforeUrl;
  final String? beforeNote;
  final int claps;
  final int fires;
  final bool myClap;
  final bool myFire;

  /// 올린 사람이 동영상을 소리와 함께 보여 주기로 했는지
  final bool videoSound;

  /// 전후 인증: '전' 사진을 올린 시각
  final DateTime? beforeAt;

  /// 전후 인증: 전후 사진이 달라진 정도(%)
  final int? changePct;

  /// 장소 인증을 한 곳의 이름
  final String? placeName;

  /// 같은 장소에서 30분 안에 함께 인증한 친구들
  final List<String> togetherWith;

  /// 전후 인증: '전'부터 '후'까지 걸린 시간
  Duration? get elapsed {
    final b = beforeAt;
    if (b == null) return null;
    final d = checkedAt.difference(b);
    return d.isNegative ? null : d;
  }

  /// 카드 구분: 같은 사람의 같은 날 인증은 하나뿐이다.
  String get key => '$nickname#$nicknameNo@${date.year}-${date.month}-${date.day}';

  int count(Reaction r) => r == Reaction.clap ? claps : fires;
  bool mine(Reaction r) => r == Reaction.clap ? myClap : myFire;

  /// 리액션을 누르거나 취소한 결과를 바로 화면에 반영할 때 쓴다.
  FeedItem withReaction(Reaction r, bool on) {
    final delta = on == mine(r) ? 0 : (on ? 1 : -1);
    return FeedItem(
      nickname: nickname,
      nicknameNo: nicknameNo,
      isMe: isMe,
      date: date,
      checkedAt: checkedAt,
      media: media,
      mediaUrl: mediaUrl,
      note: note,
      beforeUrl: beforeUrl,
      beforeNote: beforeNote,
      claps: r == Reaction.clap ? claps + delta : claps,
      fires: r == Reaction.fire ? fires + delta : fires,
      myClap: r == Reaction.clap ? on : myClap,
      myFire: r == Reaction.fire ? on : myFire,
      videoSound: videoSound,
      beforeAt: beforeAt,
      changePct: changePct,
      placeName: placeName,
      togetherWith: togetherWith,
    );
  }

  String get displayName => nicknameNo > 1 ? '$nickname $nicknameNo' : nickname;

  /// 전후 인증 카드: 전 사진과 후 사진이 모두 남아 있을 때
  bool get isBeforeAfter => beforeUrl != null && mediaUrl != null;
}

/// 오늘 찍어 둔 전후 인증의 '전' 사진
class BeforeShot {
  const BeforeShot({required this.url, this.note, this.bytes, this.takenAt});
  final String url;
  final String? note;

  /// 내려받은 '전' 사진. 구도 맞추기와 변화 감지에 쓴다. 못 받으면 null.
  final Uint8List? bytes;

  /// '전' 사진을 올린 시각
  final DateTime? takenAt;
}

/// 친구가 "같이 했어요"로 나를 태그한 오늘의 인증. 수락하면 같은 사진으로 내 인증도 올라간다.
class TogetherInvite {
  const TogetherInvite({
    required this.nickname,
    required this.nicknameNo,
    required this.date,
    required this.media,
    this.mediaUrl,
    this.note,
  });

  final String nickname;
  final int nicknameNo;
  final DateTime date;
  final FeedMedia media;
  final String? mediaUrl;
  final String? note;

  String get displayName => nicknameNo > 1 ? '$nickname $nicknameNo' : nickname;
}

/// 방장이 정한 인증 장소. 좌표는 서버만 안다.
class RoomPlace {
  const RoomPlace({required this.name, this.radius = 150});
  final String name;

  /// 인증할 수 있는 거리(m)
  final int radius;
}

/// 내 위치가 인증 장소 근처인지 서버가 판정한 결과
class PlaceCheck {
  const PlaceCheck({required this.ok, required this.distance, required this.radius});
  final bool ok;

  /// 인증 장소까지 거리(m)
  final int distance;
  final int radius;
}

/// 기록 탭의 챌린지 한 줄: 내가 참여한 챌린지 방 하나.
class ChallengeHistory {
  const ChallengeHistory({
    required this.id,
    required this.round,
    required this.status,
    required this.kind,
    required this.title,
    required this.days,
    this.startsAt,
    this.endsAt,
    this.goal,
    required this.earned,
    this.goalReachedAt,
    required this.memberCount,
  });

  final String id;

  /// 같은 친구들과 다시 한 횟수. 처음 방은 1.
  final int round;
  final RoomStatus status;
  final ChallengeKind kind;
  final String title;
  final int days;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final int? goal;
  final int earned;
  final DateTime? goalReachedAt;
  final int memberCount;

  String get challengeName => '$days일 $title';

  /// 서버 상태는 끝나는 시각이 지나도 진행 중으로 남을 수 있어 시각으로 다시 본다.
  RoomStatus statusAt(DateTime now) {
    if ((status == RoomStatus.active || status == RoomStatus.scheduled) && endsAt != null && !now.isBefore(endsAt!)) {
      return RoomStatus.finished;
    }
    if (status == RoomStatus.scheduled && startsAt != null && !now.isBefore(startsAt!)) return RoomStatus.active;
    return status;
  }

  factory ChallengeHistory.fromJson(Map<String, dynamic> j) {
    DateTime? t(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return ChallengeHistory(
      id: j['id'] as String,
      round: (j['round'] as int?) ?? 1,
      status: _status(j['status'] as String),
      kind: ChallengeKind.fromServer(j['category'] as String?),
      title: (j['title'] as String?) ?? '책상 한 구역 정리',
      days: (j['days'] as int?) ?? 3,
      startsAt: t('starts_at'),
      endsAt: t('ends_at'),
      goal: j['goal'] as int?,
      earned: (j['earned'] as int?) ?? 0,
      goalReachedAt: t('goal_reached_at'),
      memberCount: (j['member_count'] as int?) ?? 0,
    );
  }
}

/// 방 화면의 회차 정보. [nextRoomId]는 다음 회차가 열렸고 내가 그 방에 있을 때만 있다.
class RoomRound {
  const RoomRound({this.round = 1, this.nextRoomId});

  final int round;
  final String? nextRoomId;
}
