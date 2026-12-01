import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/room.dart';
import '../utils/video.dart';

/// 서버 함수가 보낸 오류 코드를 사용자 문구로 바꾼다.
String roomErrorMessage(Object error) {
  final text = error is PostgrestException ? error.message : error.toString();
  const messages = {
    'already_in_room': '참여 중인 챌린지가 너무 많아요. 한 번에 $maxOpenRooms개까지 함께할 수 있어요.',
    'invite_not_found': '초대 코드를 찾지 못했어요. 코드를 다시 확인해 주세요.',
    'invite_closed': '모집이 끝난 방이에요.',
    'room_full': '방이 가득 찼어요 (최대 4명).',
    'need_two_members': '2명 이상 모여야 시작할 수 있어요.',
    'not_host': '방장만 시작을 확정할 수 있어요.',
    'not_recruiting': '모집 중인 방이 아니에요.',
    'room_not_active': '지금은 인증 기간이 아니에요.',
    'upload_limit': '오늘 파일 올리기 횟수를 다 썼어요.',
    'date_changed': '날짜가 바뀌어 저장되지 않았습니다. 오늘 활동 후 다시 인증해 주세요.',
    'already_checked_in': '오늘은 이미 인증했어요.',
    'invalid_ticket': '사진 올리기 시간이 지났어요. 다시 시도해 주세요.',
    'not_member': '이 방의 참가자가 아니에요.',
    'before_required': '먼저 정리 전 사진을 올려 주세요.',
    'note_required': '한 줄을 적어 주세요.',
    'bad_media': '이 방에서는 올릴 수 없는 파일이에요.',
    'media_required': '사진이나 동영상을 골라 주세요.',
    'wrong_mode': '이 방의 인증 방식과 맞지 않아요.',
    'bad_title': '챌린지 이름은 2~20자로 정해 주세요.',
    'bad_days': '기간은 1일부터 60일까지 정할 수 있어요.',
    'room_not_finished': '챌린지가 끝난 뒤에 다시 할 수 있어요.',
    'own_checkin': '내 인증에는 응원할 수 없어요.',
    'checkin_not_found': '취소된 인증이에요.',
    'place_required': '인증 장소 근처에서 먼저 위치를 확인해 주세요.',
    'place_host_only': '방장만 인증 장소를 정할 수 있어요.',
    'no_place': '이 방에는 인증 장소가 없어요.',
    'bad_place': '위치를 읽지 못했어요. 다시 시도해 주세요.',
    'tag_not_found': '이미 답했거나 지난 같이 했어요예요.',
  };
  for (final entry in messages.entries) {
    if (text.contains(entry.key)) return entry.value;
  }
  return '잠시 후 다시 시도해 주세요.';
}

/// 한 계정이 동시에 참여할 수 있는 열린 방(모집·예약·진행 중) 수. 서버 _has_open_room()과 같은 값.
const maxOpenRooms = 5;

/// 방 생성·참가·시작·인증·이탈. 모든 규칙 계산은 서버 DB 함수가 한다.
abstract class RoomService {
  /// 내가 들어가 있는 열린 방들, 최근에 만든 방부터.
  Future<List<String>> myRoomIds();
  Future<RoomSummary> summary(String roomId);
  Future<List<RoomMember>> members(String roomId);
  Future<InvitePreview?> preview(String code);
  Future<String> create(
    String nickname, {
    CheckinMode mode = CheckinMode.result,
    ChallengeKind kind = ChallengeKind.tidy,
    String title = '책상 한 구역 정리',
    int days = 3,
    bool captureOnly = false,
  });
  Future<String> join(String code, String nickname);

  /// 끝난 방 [prevRoomId]의 친구들과 다음 회차 방을 만든다. 이미 열렸으면 그 방을 돌려준다.
  Future<String> restart(
    String prevRoomId,
    String nickname, {
    required CheckinMode mode,
    required ChallengeKind kind,
    required String title,
    required int days,
  });

  /// 몇 회차인지와 다음 회차 방. 서버가 모르면 1회차로 본다.
  Future<RoomRound> round(String roomId);

  /// 최근 7일 안에 끝났고 아직 다시 하지 않은 내 방들.
  Future<List<String>> finishedRoomIds();

  /// 기록 탭: 내가 참여한 모든 챌린지, 최근에 만든 방부터.
  Future<List<ChallengeHistory>> history();
  /// 시작 확정. [tomorrow]면 내일 0시(한국 시간)에 시작하고, 아니면 오늘이 1일차다.
  Future<void> confirmStart(String roomId, {bool tomorrow = false});
  Future<void> leave(String roomId);

  /// 오늘 인증을 저장한다. 사진은 이미 압축한 JPEG, 동영상은 확인을 마친 파일.
  /// 가벼운 인증은 [photo]·[video] 없이 한 줄만 보낸다. 전후 인증은 [photo]가 '후' 사진이다.
  /// 전후 인증은 [changePct]에 전후 사진이 달라진 정도(%)를 함께 남긴다.
  Future<void> checkIn(String roomId, {Uint8List? photo, CheckinVideo? video, required String note, int? changePct});

  /// 방금 올린 내 인증에 같이 한 친구들을 태그한다. 친구가 수락하면 친구 인증도 올라간다.
  Future<void> tagTogether(String roomId, List<RoomMember> friends);

  /// 나를 태그한 오늘의 인증들 (수락·거절 대기). 서버가 모르면 빈 목록.
  Future<List<TogetherInvite>> togetherInvites(String roomId);

  /// 태그에 답한다. 수락하면 같은 사진으로 내 인증이 올라간다.
  Future<void> answerTogether(String roomId, TogetherInvite invite, {required bool accept});

  /// 방의 인증 장소. 없거나 서버가 모르면 null.
  Future<RoomPlace?> place(String roomId);

  /// 방장이 인증 장소를 정한다. [name]이 null이면 장소를 지운다.
  Future<void> setPlace(String roomId, {String? name, double? lat, double? lng, int radius = 150});

  /// 지금 위치가 인증 장소 근처인지 서버에 확인한다. 근처면 30분 동안 인증할 수 있다.
  Future<PlaceCheck> verifyPlace(String roomId, {required double lat, required double lng, double? accuracy});

  /// 전후 인증의 '전' 사진과 한 줄을 올려 둔다.
  Future<void> saveBefore(String roomId, Uint8List jpeg, String note);

  /// 오늘 올려 둔 '전' 사진. 없으면 null.
  Future<BeforeShot?> beforeToday(String roomId);

  /// 방 피드: 참가자들의 인증 카드, 최신순.
  Future<List<FeedItem>> feed(String roomId);

  /// 응원 리액션 누르기/취소. 눌린 상태면 true.
  Future<bool> toggleReaction(String roomId, FeedItem item, Reaction reaction);

  Future<List<MyCheckin>> myCheckins(String roomId);

  /// 사진·메모만 지운다. 완료 체크와 획득 보상은 남는다.
  Future<void> deletePhoto(String roomId, DateTime date);

  /// 완료 체크를 무효로 하고 사진·메모를 지운다. 획득 보상은 남는다.
  Future<void> cancelCheckin(String roomId, DateTime date);
}

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class SupabaseRoomService implements RoomService {
  SupabaseClient get _db => Supabase.instance.client;

  Map<String, dynamic> _first(dynamic rows) => (rows as List).first as Map<String, dynamic>;

  @override
  Future<List<String>> myRoomIds() async {
    try {
      final rows = await _db.rpc('my_room_ids') as List;
      return [for (final r in rows) (r as Map<String, dynamic>)['id'] as String];
    } on PostgrestException catch (e) {
      // 서버에 my_room_ids가 아직 없으면 예전 함수로 방 하나만 가져온다.
      if (e.code != 'PGRST202' && !e.message.contains('my_room_ids')) rethrow;
      final id = await _db.rpc('my_room_id') as String?;
      return id == null ? [] : [id];
    }
  }

  /// 새 서버 함수가 아직 적용되지 않은 서버면 [fallback]을 쓴다.
  Future<T> _orOld<T>(String fn, Future<T> Function() call, T fallback) async {
    try {
      return await call();
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.message.contains(fn)) return fallback;
      rethrow;
    }
  }

  @override
  Future<String> restart(
    String prevRoomId,
    String nickname, {
    required CheckinMode mode,
    required ChallengeKind kind,
    required String title,
    required int days,
  }) async =>
      await _db.rpc('restart_room', params: {
        'prev': prevRoomId,
        'nick': nickname,
        'mode': mode.serverName,
        'category': kind.serverName,
        'title': title,
        'days': days,
      }) as String;

  @override
  Future<RoomRound> round(String roomId) => _orOld('room_round', () async {
        final rows = await _db.rpc('room_round', params: {'r': roomId}) as List;
        if (rows.isEmpty) return const RoomRound();
        final j = rows.first as Map<String, dynamic>;
        return RoomRound(round: (j['round'] as int?) ?? 1, nextRoomId: j['next_room_id'] as String?);
      }, const RoomRound());

  @override
  Future<List<String>> finishedRoomIds() => _orOld('my_finished_room_ids', () async {
        final rows = await _db.rpc('my_finished_room_ids') as List;
        return [for (final r in rows) (r as Map<String, dynamic>)['id'] as String];
      }, const <String>[]);

  @override
  Future<List<ChallengeHistory>> history() => _orOld('my_challenge_history', () async {
        final rows = await _db.rpc('my_challenge_history') as List;
        return [for (final r in rows) ChallengeHistory.fromJson(r as Map<String, dynamic>)];
      }, const <ChallengeHistory>[]);

  @override
  Future<RoomSummary> summary(String roomId) async =>
      RoomSummary.fromJson(_first(await _db.rpc('room_summary', params: {'r': roomId})));

  @override
  Future<List<RoomMember>> members(String roomId) async {
    final rows = await _db.rpc('room_members_view', params: {'r': roomId}) as List;
    return rows.map((r) => RoomMember.fromJson(r as Map<String, dynamic>)).toList();
  }

  @override
  Future<InvitePreview?> preview(String code) async {
    final rows = await _db.rpc('invite_preview', params: {'code': code}) as List;
    return rows.isEmpty ? null : InvitePreview.fromJson(rows.first as Map<String, dynamic>);
  }

  @override
  Future<String> create(
    String nickname, {
    CheckinMode mode = CheckinMode.result,
    ChallengeKind kind = ChallengeKind.tidy,
    String title = '책상 한 구역 정리',
    int days = 3,
    bool captureOnly = false,
  }) async {
    final row = await _db.rpc('create_room', params: {
      'nick': nickname,
      'mode': mode.serverName,
      'category': kind.serverName,
      'title': title,
      'days': days,
      // 서버에 이 설정이 없던 때와도 맞도록 켰을 때만 보낸다.
      if (captureOnly) 'capture_only': true,
    });
    return (row as Map<String, dynamic>)['id'] as String;
  }

  @override
  Future<String> join(String code, String nickname) async =>
      await _db.rpc('join_room', params: {'code': code, 'nick': nickname}) as String;

  @override
  Future<void> confirmStart(String roomId, {bool tomorrow = false}) =>
      _db.rpc('confirm_start', params: {'r': roomId, 'tomorrow': tomorrow});

  @override
  Future<void> leave(String roomId) => _db.rpc('leave_room', params: {'r': roomId});

  @override
  Future<List<MyCheckin>> myCheckins(String roomId) async {
    final rows = await _db.rpc('my_checkins', params: {'r': roomId}) as List;
    return rows.map((r) => MyCheckin.fromJson(r as Map<String, dynamic>)).toList();
  }

  @override
  Future<void> deletePhoto(String roomId, DateTime date) => _removeAfter(
      _db.rpc('delete_checkin_photo', params: {'r': roomId, 'd': _day(date)}));

  @override
  Future<void> cancelCheckin(String roomId, DateTime date) => _removeAfter(
      _db.rpc('cancel_checkin', params: {'r': roomId, 'd': _day(date)}));

  /// 서버에서 목록 제외가 끝난 뒤 파일을 지운다. 파일 삭제가 실패해도
  /// 이미 아무도 볼 수 없고, 남은 파일은 운영 점검에서 7일 안에 정리한다.
  Future<void> _removeAfter(Future<dynamic> call) async {
    final result = await call;
    final paths = result is List ? result.cast<String>() : [if (result is String) result];
    if (paths.isEmpty) return;
    try {
      await _db.storage.from('checkins').remove(paths);
    } catch (_) {}
  }

  /// 서버가 발급한 경로에 파일을 올리고 그 경로의 발급 ID를 돌려준다.
  Future<String> _upload(String roomId, Uint8List bytes, String ext, String contentType) async {
    final ticket = await _db.rpc('issue_upload', params: {'r': roomId, 'ext': ext}) as Map<String, dynamic>;
    await _db.storage.from('checkins').uploadBinary(
          ticket['path'] as String,
          bytes,
          fileOptions: FileOptions(contentType: contentType),
        );
    return ticket['id'] as String;
  }

  @override
  Future<void> saveBefore(String roomId, Uint8List jpeg, String note) async {
    final ticket = await _upload(roomId, jpeg, 'jpg', 'image/jpeg');
    await _removeAfter(_db.rpc('save_before', params: {'r': roomId, 'ticket': ticket, 'note': note}));
  }

  @override
  Future<BeforeShot?> beforeToday(String roomId) async {
    final rows = await _db.rpc('my_before_today', params: {'r': roomId}) as List;
    if (rows.isEmpty) return null;
    final row = rows.first as Map<String, dynamic>;
    final path = row['path'] as String;
    final url = await _db.storage.from('checkins').createSignedUrl(path, 3600);
    Uint8List? bytes;
    try {
      bytes = await _db.storage.from('checkins').download(path);
    } catch (_) {
      // 못 받으면 주소로만 보여 주고, 구도 맞추기와 변화 감지는 건너뛴다.
    }
    final at = row['created_at'] as String?;
    return BeforeShot(url: url, note: row['note'] as String?, bytes: bytes, takenAt: at == null ? null : DateTime.parse(at));
  }

  @override
  Future<void> tagTogether(String roomId, List<RoomMember> friends) => _db.rpc('tag_together', params: {
        'r': roomId,
        'nicks': [for (final f in friends) f.nickname],
        'nos': [for (final f in friends) f.nicknameNo],
      });

  @override
  Future<List<TogetherInvite>> togetherInvites(String roomId) async {
    final List rows;
    try {
      rows = await _db.rpc('my_together_invites', params: {'r': roomId}) as List;
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.message.contains('my_together_invites')) return [];
      rethrow;
    }
    final maps = rows.cast<Map<String, dynamic>>();
    final paths = [for (final r in maps) if (r['media_path'] != null) r['media_path'] as String];
    final urls = <String, String>{};
    if (paths.isNotEmpty) {
      for (final s in await _db.storage.from('checkins').createSignedUrlsResult(paths, 3600)) {
        if (s is SignedUrlSuccess) urls[s.path] = s.signedUrl;
      }
    }
    return [
      for (final r in maps)
        TogetherInvite(
          nickname: r['nickname'] as String,
          nicknameNo: r['nickname_no'] as int,
          date: DateTime.parse(r['slot_date'] as String),
          media: switch (r['media_type']) {
            'video' => FeedMedia.video,
            'none' => FeedMedia.none,
            _ => FeedMedia.photo,
          },
          mediaUrl: urls[r['media_path']],
          note: r['note'] as String?,
        ),
    ];
  }

  @override
  Future<void> answerTogether(String roomId, TogetherInvite invite, {required bool accept}) =>
      _db.rpc('answer_together', params: {
        'r': roomId,
        'nick': invite.nickname,
        'nick_no': invite.nicknameNo,
        'd': _day(invite.date),
        'accept': accept,
      });

  @override
  Future<RoomPlace?> place(String roomId) async {
    try {
      final rows = await _db.rpc('room_place', params: {'r': roomId}) as List;
      if (rows.isEmpty) return null;
      final row = rows.first as Map<String, dynamic>;
      return RoomPlace(name: row['place_name'] as String, radius: (row['place_radius'] as int?) ?? 150);
    } on PostgrestException catch (e) {
      // 서버에 장소 인증이 아직 없으면 장소 없는 방으로 본다.
      if (e.code == 'PGRST202' || e.message.contains('room_place')) return null;
      rethrow;
    }
  }

  @override
  Future<void> setPlace(String roomId, {String? name, double? lat, double? lng, int radius = 150}) =>
      _db.rpc('set_room_place', params: {'r': roomId, 'name': name, 'lat': lat, 'lng': lng, 'radius': radius});

  @override
  Future<PlaceCheck> verifyPlace(String roomId, {required double lat, required double lng, double? accuracy}) async {
    final rows = await _db.rpc('verify_place', params: {'r': roomId, 'lat': lat, 'lng': lng, 'accuracy': accuracy}) as List;
    final row = rows.first as Map<String, dynamic>;
    return PlaceCheck(
      ok: row['ok'] as bool,
      distance: row['distance_m'] as int,
      radius: row['place_radius'] as int,
    );
  }

  @override
  Future<List<FeedItem>> feed(String roomId) async {
    final rows = (await _db.rpc('room_feed', params: {'r': roomId}) as List).cast<Map<String, dynamic>>();
    final paths = <String>{
      for (final r in rows) ...[
        if (r['media_path'] != null) r['media_path'] as String,
        if (r['before_path'] != null) r['before_path'] as String,
      ],
    }.toList();
    // 자동 새로고침 때마다 주소가 바뀌면 사진이 다시 로드되므로, 50분 동안은 같은 주소를 쓴다.
    final now = DateTime.now();
    _urlCache.removeWhere((_, v) => now.isAfter(v.$2));
    final missing = paths.where((p) => !_urlCache.containsKey(p)).toList();
    if (missing.isNotEmpty) {
      for (final s in await _db.storage.from('checkins').createSignedUrlsResult(missing, 3600)) {
        if (s is SignedUrlSuccess) _urlCache[s.path] = (s.signedUrl, now.add(const Duration(minutes: 50)));
      }
    }
    final urls = {for (final p in paths) if (_urlCache[p] != null) p: _urlCache[p]!.$1};
    return [
      for (final r in rows)
        FeedItem(
          nickname: r['nickname'] as String,
          nicknameNo: r['nickname_no'] as int,
          isMe: r['is_me'] as bool,
          date: DateTime.parse(r['slot_date'] as String),
          checkedAt: DateTime.parse(r['checked_at'] as String),
          media: switch (r['media_type']) {
            'video' => FeedMedia.video,
            'none' => FeedMedia.none,
            _ => FeedMedia.photo,
          },
          mediaUrl: urls[r['media_path']],
          note: r['note'] as String?,
          beforeUrl: urls[r['before_path']],
          beforeNote: r['before_note'] as String?,
          claps: (r['clap_count'] as int?) ?? 0,
          fires: (r['fire_count'] as int?) ?? 0,
          myClap: (r['my_clap'] as bool?) ?? false,
          myFire: (r['my_fire'] as bool?) ?? false,
          videoSound: (r['video_sound'] as bool?) ?? false,
          beforeAt: r['before_at'] == null ? null : DateTime.parse(r['before_at'] as String),
          changePct: r['change_pct'] as int?,
          placeName: r['place_name'] as String?,
          togetherWith: [for (final n in (r['together_with'] as List?) ?? const []) n as String],
        ),
    ];
  }

  final _urlCache = <String, (String, DateTime)>{};

  @override
  Future<bool> toggleReaction(String roomId, FeedItem item, Reaction reaction) async {
    final d = item.date;
    return await _db.rpc('toggle_reaction', params: {
      'r': roomId,
      'nick': item.nickname,
      'nick_no': item.nicknameNo,
      'd': '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
      'emoji': reaction.serverName,
    }) as bool;
  }

  @override
  Future<void> checkIn(String roomId,
      {Uint8List? photo, CheckinVideo? video, required String note, int? changePct}) async {
    String? ticket;
    if (video != null) {
      ticket = await _upload(roomId, video.bytes, video.ext, video.contentType);
    } else if (photo != null) {
      ticket = await _upload(roomId, photo, 'jpg', 'image/jpeg');
    }
    final slot = await _db.rpc('submit_checkin', params: {
      'r': roomId,
      'ticket': ticket,
      'note': note.isEmpty ? null : note,
    });
    if (video != null && video.sound && slot is Map && slot['slot_date'] != null) {
      // 소리 설정을 못 남겨도 인증은 이미 저장됐으니 음소거로 보일 뿐이다.
      try {
        await _db.rpc('set_checkin_sound', params: {'r': roomId, 'd': slot['slot_date'], 'sound': true});
      } catch (_) {}
    }
    if (changePct != null && slot is Map && slot['slot_date'] != null) {
      // 변화량을 못 남겨도 인증은 이미 저장됐으니 카드에 변화량이 안 보일 뿐이다.
      try {
        await _db.rpc('set_checkin_change', params: {'r': roomId, 'd': slot['slot_date'], 'pct': changePct});
      } catch (_) {}
    }
  }
}
