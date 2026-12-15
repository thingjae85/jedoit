import 'room.dart';

/// 서버에서 다시 받은 방 정보가 지금 화면에 있는 것과 같은지 비교한다.
/// 같으면 화면을 다시 그리지 않고, 바뀐 피드 카드만 새로 그리게 이전 것을 그대로 쓴다.

bool sameSummary(RoomSummary? a, RoomSummary? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  return a.id == b.id &&
      a.status == b.status &&
      a.inviteCode == b.inviteCode &&
      a.isHost == b.isHost &&
      a.recruitExpiresAt == b.recruitExpiresAt &&
      a.startsAt == b.startsAt &&
      a.endsAt == b.endsAt &&
      a.startCount == b.startCount &&
      a.activeCount == b.activeCount &&
      a.totalElements == b.totalElements &&
      a.goal == b.goal &&
      a.earned == b.earned &&
      a.validCount == b.validCount &&
      a.goalReachedAt == b.goalReachedAt &&
      a.checkinMode == b.checkinMode &&
      a.kind == b.kind &&
      a.title == b.title &&
      a.days == b.days &&
      a.captureOnly == b.captureOnly;
}

bool sameMember(RoomMember a, RoomMember b) =>
    a.nickname == b.nickname &&
    a.nicknameNo == b.nicknameNo &&
    a.isMe == b.isMe &&
    a.isHost == b.isHost &&
    a.checkins == b.checkins;

bool sameFeedItem(FeedItem a, FeedItem b) =>
    identical(a, b) ||
    (a.key == b.key &&
        a.nickname == b.nickname &&
        a.nicknameNo == b.nicknameNo &&
        a.isMe == b.isMe &&
        a.date == b.date &&
        a.checkedAt == b.checkedAt &&
        a.media == b.media &&
        a.mediaUrl == b.mediaUrl &&
        a.note == b.note &&
        a.beforeUrl == b.beforeUrl &&
        a.beforeNote == b.beforeNote &&
        a.claps == b.claps &&
        a.fires == b.fires &&
        a.myClap == b.myClap &&
        a.myFire == b.myFire &&
        a.videoSound == b.videoSound &&
        a.beforeAt == b.beforeAt &&
        a.changePct == b.changePct &&
        a.placeName == b.placeName &&
        _sameList(a.togetherWith, b.togetherWith, (x, y) => x == y));

bool sameMine(MyCheckin a, MyCheckin b) =>
    a.date == b.date && a.valid == b.valid && a.hasPhoto == b.hasPhoto && a.memo == b.memo;

bool sameRound(RoomRound a, RoomRound b) => a.round == b.round && a.nextRoomId == b.nextRoomId;

bool samePlace(RoomPlace? a, RoomPlace? b) =>
    identical(a, b) || (a != null && b != null && a.name == b.name && a.radius == b.radius);

bool sameInvite(TogetherInvite a, TogetherInvite b) =>
    a.nickname == b.nickname &&
    a.nicknameNo == b.nicknameNo &&
    a.date == b.date &&
    a.media == b.media &&
    a.mediaUrl == b.mediaUrl &&
    a.note == b.note;

bool sameList<T>(List<T> a, List<T> b, bool Function(T, T) same) => _sameList(a, b, same);

bool _sameList<T>(List<T> a, List<T> b, bool Function(T, T) same) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!same(a[i], b[i])) return false;
  }
  return true;
}

/// 새 피드에서 내용이 그대로인 카드는 이전 것을 그대로 쓴다. 그러면 바뀐 카드만 다시 그려진다.
List<FeedItem> mergeFeed(List<FeedItem> old, List<FeedItem> fresh) {
  final byKey = {for (final f in old) f.key: f};
  return [
    for (final f in fresh)
      if (byKey[f.key] case final o? when sameFeedItem(o, f)) o else f,
  ];
}
