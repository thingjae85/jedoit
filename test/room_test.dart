import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Tristate;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jeoduit/utils/format.dart';
import 'package:jeoduit/models/mission_record.dart';
import 'package:jeoduit/models/room.dart';
import 'package:jeoduit/screens/checkin_screen.dart';
import 'package:jeoduit/services/geocode.dart';
import 'package:jeoduit/services/location.dart';
import 'package:jeoduit/utils/before_after.dart';
import 'package:jeoduit/widgets/place_setup.dart';
import 'package:jeoduit/screens/records_screen.dart';
import 'package:jeoduit/services/record_repository.dart';
import 'package:jeoduit/screens/room_entry_screen.dart';
import 'package:jeoduit/screens/room_screen.dart';
import 'package:jeoduit/services/chat_service.dart';
import 'package:jeoduit/services/room_service.dart';
import 'package:jeoduit/utils/photo.dart';
import 'package:jeoduit/utils/video.dart';
import 'package:jeoduit/widgets/room_feed.dart';
import 'package:jeoduit/theme.dart';
import 'package:jeoduit/widgets/skin.dart';
import 'package:jeoduit/widgets/desk_view.dart';
import 'package:jeoduit/widgets/challenge_list.dart';
import 'package:jeoduit/utils/single_flight.dart';

final _now = DateTime.utc(2026, 11, 11, 3); // 11/11 12:00 KST

RoomSummary _summary({
  RoomStatus status = RoomStatus.recruiting,
  int earned = 0,
  int active = 1,
  int? n0,
  int? goal,
  int total = 3,
}) =>
    RoomSummary(
      id: 'room-1',
      status: status,
      inviteCode: 'ABCD2345',
      isHost: true,
      recruitExpiresAt: _now.add(const Duration(hours: 20)),
      startsAt: status == RoomStatus.recruiting ? null : _now.subtract(const Duration(hours: 12)),
      endsAt: status == RoomStatus.recruiting ? null : _now.add(const Duration(days: 2, hours: 12)),
      startCount: n0,
      activeCount: active,
      totalElements: total,
      goal: goal,
      earned: earned,
      validCount: earned,
    );

class _FakeChat implements ChatService {
  final stored = <ChatMessage>[];

  void add(String nick, String body, {bool isMe = false}) => stored.add(ChatMessage(
        id: stored.length + 1,
        nickname: nick,
        nicknameNo: 1,
        isMe: isMe,
        body: body,
        sentAt: DateTime.utc(2026, 11, 14, 3, stored.length),
      ));

  @override
  Future<List<ChatMessage>> messages(String roomId, {int after = 0}) async =>
      stored.where((m) => m.id > after).toList();

  @override
  Future<void> send(String roomId, String body, {int? replyTo, CheckinRef? replyCheckin}) async =>
      add('명재', body, isMe: true);

  /// 메시지 반응을 몇 번 물어봤는지
  int reactionCalls = 0;

  @override
  Future<Map<int, List<ReactionCount>>> reactions(String roomId) async {
    reactionCalls++;
    return {};
  }

  @override
  Future<bool> toggleReaction(String roomId, int messageId, MessageEmoji emoji) async => true;

  /// 실시간 연결이 살아 있는 것처럼 굴지. 살아 있으면 구독하자마자 알려 준다.
  bool live = false;

  /// 구독한 화면들(방 화면이 먼저, 단톡방이 다음)의 실시간 소식 받는 곳
  final checkinListeners = <void Function()>[];
  final reactionListeners = <void Function()>[];
  void Function()? get onCheckin => checkinListeners.firstOrNull;

  @override
  void Function() listen(String roomId, void Function() onNew,
      {void Function()? onCheckin, void Function()? onReaction, void Function(bool live)? onStatus}) {
    if (onCheckin != null) checkinListeners.add(onCheckin);
    if (onReaction != null) reactionListeners.add(onReaction);
    if (live) onStatus?.call(true);
    return () {
      checkinListeners.remove(onCheckin);
      reactionListeners.remove(onReaction);
    };
  }
}

class _FakeRooms implements RoomService {
  RoomSummary current = _summary();
  List<RoomMember> people = [
    const RoomMember(nickname: '명재', nicknameNo: 1, isMe: true, isHost: true, checkins: 0),
  ];
  final created = <String>[];
  final joined = <String>[];
  Uint8List? uploaded;
  Object? joinError;

  @override
  Future<List<String>> myRoomIds() async => [];
  /// 서버에 보낸 요청 이름. 요청 수를 셀 때 쓴다.
  final calls = <String>[];

  /// 있으면 방 요약 답을 이것이 끝날 때까지 늦춘다(느린 서버 흉내).
  Future<void>? slow;

  @override
  Future<RoomSummary> summary(String roomId) async {
    calls.add('summary');
    if (slow != null) await slow;
    return current;
  }

  @override
  Future<List<RoomMember>> members(String roomId) async {
    calls.add('members');
    return people;
  }
  @override
  Future<InvitePreview?> preview(String code) async => code == 'ABCD2345'
      ? InvitePreview(status: RoomStatus.recruiting, memberCount: 2, recruitExpiresAt: DateTime.now().add(const Duration(hours: 3)))
      : null;
  @override
  Future<String> create(
    String nickname, {
    CheckinMode mode = CheckinMode.result,
    ChallengeKind kind = ChallengeKind.tidy,
    String title = '책상 한 구역 정리',
    int days = 3,
    bool captureOnly = false,
  }) async {
    if (captureOnly) created.add('captureOnly');
    created.add(kind == ChallengeKind.tidy && days == 3
        ? '$nickname:${mode.serverName}'
        : '$nickname:${mode.serverName}:${kind.serverName}:$title:$days');
    return 'room-1';
  }

  final restarted = <String>[];
  RoomRound roundInfo = const RoomRound();
  @override
  Future<String> restart(String prevRoomId, String nickname,
      {required CheckinMode mode, required ChallengeKind kind, required String title, required int days}) async {
    restarted.add('$prevRoomId:$nickname:${mode.serverName}:${kind.serverName}:$title:$days');
    return 'room-2';
  }

  @override
  Future<RoomRound> round(String roomId) async {
    calls.add('round');
    return roundInfo;
  }
  @override
  Future<List<String>> finishedRoomIds() async => [];
  @override
  Future<List<ChallengeHistory>> history() async => [];

  @override
  Future<String> join(String code, String nickname) async {
    if (joinError != null) throw joinError!;
    joined.add('$code:$nickname');
    return 'room-1';
  }

  final starts = <bool>[];
  @override
  Future<void> confirmStart(String roomId, {bool tomorrow = false}) async => starts.add(tomorrow);
  @override
  Future<void> leave(String roomId) async {}
  @override
  Future<void> checkIn(String roomId, {Uint8List? photo, CheckinVideo? video, required String note, int? changePct}) async {
    uploaded = photo;
    changes.add(changePct);
    uploadedVideo = video;
    notes.add(note);
  }

  CheckinVideo? uploadedVideo;
  final notes = <String>[];
  final changes = <int?>[];

  RoomPlace? roomPlace;
  final placeCalls = <String>[];

  /// 장소까지 거리(m). 이 거리로 판정한다.
  int placeDistance = 40;

  @override
  Future<RoomPlace?> place(String roomId) async {
    calls.add('place');
    return roomPlace;
  }

  final tagged = <String>[];
  List<TogetherInvite> invites = [];
  final answers = <String>[];

  @override
  Future<void> tagTogether(String roomId, List<RoomMember> friends) async =>
      tagged.addAll(friends.map((f) => f.displayName));

  @override
  Future<List<TogetherInvite>> togetherInvites(String roomId) async => invites;

  @override
  Future<void> answerTogether(String roomId, TogetherInvite invite, {required bool accept}) async {
    answers.add('${invite.nickname}:$accept');
    invites = [];
  }

  @override
  Future<void> setPlace(String roomId, {String? name, double? lat, double? lng, int radius = 150}) async {
    placeCalls.add('$name $lat,$lng $radius');
    roomPlace = name == null ? null : RoomPlace(name: name, radius: radius);
  }

  @override
  Future<PlaceCheck> verifyPlace(String roomId, {required double lat, required double lng, double? accuracy}) async {
    placeCalls.add('verify $lat,$lng');
    final r = roomPlace?.radius ?? 150;
    return PlaceCheck(ok: placeDistance <= r, distance: placeDistance, radius: r);
  }
  List<FeedItem> feedItems = [];
  BeforeShot? before;
  Uint8List? savedBefore;

  @override
  Future<void> saveBefore(String roomId, Uint8List jpeg, String note) async {
    savedBefore = jpeg;
    notes.add('before:$note');
  }

  @override
  Future<BeforeShot?> beforeToday(String roomId) async => before;

  /// 있으면 피드 답을 이것이 끝날 때까지 늦춘다. 답은 요청한 때의 피드다(늦게 도착하는 오래된 응답 흉내).
  Future<void>? slowFeed;

  @override
  Future<List<FeedItem>> feed(String roomId) async {
    calls.add('feed');
    final snapshot = feedItems;
    final wait = slowFeed;
    if (wait != null) await wait;
    return snapshot;
  }

  final reactions = <String>[];

  @override
  Future<bool> toggleReaction(String roomId, FeedItem item, Reaction reaction) async {
    reactions.add('${item.nickname}:${reaction.serverName}');
    return !item.mine(reaction);
  }

  List<MyCheckin> mine = [];
  final actions = <String>[];

  bool failMine = false;

  @override
  Future<List<MyCheckin>> myCheckins(String roomId) async {
    if (failMine) throw StateError('my_checkins 없음');
    return mine;
  }

  @override
  Future<void> deletePhoto(String roomId, DateTime date) async {
    actions.add('photo ${date.day}');
    mine = [for (final c in mine) c.date == date ? MyCheckin(date: c.date, valid: c.valid, hasPhoto: false) : c];
    current = _summary(status: RoomStatus.active, earned: current.earned, active: 3, n0: 4, goal: 7, total: 10);
  }

  @override
  Future<void> cancelCheckin(String roomId, DateTime date) async {
    actions.add('cancel ${date.day}');
    mine = [for (final c in mine) c.date == date ? MyCheckin(date: c.date, valid: false, hasPhoto: false) : c];
  }
}

Widget _wrap(Widget child) => MaterialApp(home: child);

/// 챌린지 만들기에서 다음 단계로.
Future<void> _next(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, '다음'));
  await tester.pumpAndSettle();
}

/// 'mvhd' 상자만 있는 가짜 MP4. [version] 1이면 64비트 길이를 쓴다.
Uint8List _fakeMp4(double seconds, {int version = 0}) {
  const timescale = 600;
  final duration = (seconds * timescale).round();
  final b = BytesBuilder()
    ..add([0, 0, 0, 0, 0x66, 0x74, 0x79, 0x70]) // ftyp 머리 흉내
    ..add([0, 0, 0, 120])
    ..add('mvhd'.codeUnits)
    ..add([version, 0, 0, 0]);
  final d = ByteData(version == 1 ? 28 : 16);
  if (version == 1) {
    d.setUint32(16, timescale);
    d.setUint32(20, 0);
    d.setUint32(24, duration);
  } else {
    d.setUint32(8, timescale);
    d.setUint32(12, duration);
  }
  b.add(d.buffer.asUint8List());
  b.add(List.filled(64, 0));
  return b.toBytes();
}

FeedItem _feedItem(
        {String nick = '철수',
        FeedMedia media = FeedMedia.photo,
        String? url,
        String? note,
        String? beforeUrl,
        String? beforeNote,
        bool isMe = false,
        int claps = 0,
        String? place,
        List<String> together = const []}) =>
    FeedItem(
      nickname: nick,
      nicknameNo: 1,
      isMe: isMe,
      claps: claps,
      date: DateTime(2026, 11, 11),
      checkedAt: DateTime(2026, 11, 11, 21, 5),
      media: media,
      mediaUrl: url,
      note: note,
      beforeUrl: beforeUrl,
      beforeNote: beforeNote,
      beforeAt: beforeUrl == null ? null : DateTime(2026, 11, 11, 20, 23),
      changePct: beforeUrl == null ? null : 37,
      placeName: place,
      togetherWith: together,
    );

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  PlaceSetupSheet.mapEnabled = false;
  test('초대 링크는 앱 주소에 invite 값만 붙인다', () {
    final link = inviteLink(Uri.parse('https://thingjae85.github.io/jedoit/?code=abc#/x'), 'ABCD2345');
    expect(link, 'https://thingjae85.github.io/jedoit/?invite=ABCD2345');
  });

  test('예약 방은 시작 시각이 지나면 진행 중, 종료 시각이 지나면 끝난 것으로 본다', () {
    final s = _summary(status: RoomStatus.scheduled);
    expect(s.statusAt(_now), RoomStatus.active);
    expect(s.statusAt(_now.add(const Duration(days: 3))), RoomStatus.finished);
    expect(_summary().statusAt(_now.add(const Duration(days: 1))), RoomStatus.expired);
  });

  test('서버 오류 코드를 사용자 문구로 바꾼다', () {
    expect(roomErrorMessage(Exception('date_changed')), contains('날짜가 바뀌어'));
    expect(roomErrorMessage(Exception('???')), '잠시 후 다시 시도해 주세요.');
  });

  test('인증 사진은 긴 변 1280px 이하 JPEG로 다시 만들고 1MiB를 넘지 않는다', () {
    final big = img.Image(width: 3000, height: 2000);
    img.fill(big, color: img.ColorRgb8(120, 160, 140));
    final png = img.encodePng(big);
    final out = prepareCheckinPhoto(png);
    final decoded = img.decodeJpg(out)!;
    expect(decoded.width, 1280);
    expect(out.length, lessThanOrEqualTo(maxOutputBytes));
    expect(decoded.exif.isEmpty, isTrue);
    expect(() => prepareCheckinPhoto(Uint8List.fromList([1, 2, 3])), throwsA(isA<PhotoException>()));
  });

  testWidgets('챌린지 만들기: 활동 → 규칙 → 확인 세 단계로 만들고, 완료 화면에서 실제 초대 코드를 보여 준다', (tester) async {
    _tall(tester);
    SharedPreferences.setMockInitialValues({});
    final rooms = _FakeRooms();
    String? result;
    await tester.pumpWidget(_wrap(Builder(
      builder: (context) => TextButton(
        onPressed: () async => result = await Navigator.of(context)
            .push<String>(MaterialPageRoute(builder: (_) => RoomEntryScreen(rooms: rooms))),
        child: const Text('open'),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // 1단계: 활동만 고른다. 기간·기록 방식은 아직 보이지 않는다.
    expect(find.text('우리 함께 무엇을 해볼까요?'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('stepText'))).data, '1 활동');
    expect(find.text('얼마나 함께할까요?'), findsNothing);
    expect(find.widgetWithText(TextField, '책상 한 구역 정리'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();

    // 2단계: 규칙. 닉네임은 아직 묻지 않는다.
    expect(find.text('우리만의 규칙을 정해볼까요?'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('stepText'))).data, '2 규칙');
    expect(find.widgetWithText(TextField, '이 방에서 쓸 닉네임'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();
    expect(rooms.created, isEmpty);

    // 3단계: 확인. 닉네임이 없으면 입력 칸이 열려 있고, 이유를 알려 준다.
    expect(find.text('이대로 함께 시작할까요?'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('stepText'))).data, '3 확인');
    expect(find.text('방에서 쓸 닉네임을 2~10자로 적어 주세요'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '이 방에서 쓸 닉네임'), '명');
    await tester.pump();
    expect(find.text('닉네임은 2~10자로 정해 주세요'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '챌린지 만들기')).onPressed, isNull);

    await tester.enterText(find.widgetWithText(TextField, '이 방에서 쓸 닉네임'), '명재');
    await tester.pump();
    final summary = find.byKey(const Key('summary'));
    expect(find.descendant(of: summary, matching: find.text('책상 한 구역 정리')), findsOneWidget);
    expect(find.descendant(of: summary, matching: find.text('전후 비교')), findsOneWidget);
    expect(find.descendant(of: summary, matching: find.text('1~4명')), findsOneWidget);
    expect(find.descendant(of: summary, matching: find.text('하루 한 번')), findsOneWidget);
    expect(find.descendant(of: summary, matching: find.text('1인당 2회')), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, '챌린지 만들기'));
    await tester.tap(find.widgetWithText(FilledButton, '챌린지 만들기'));
    await tester.pumpAndSettle();
    // 정리는 전후 비교를 추천한다.
    expect(rooms.created, ['명재:before_after']);

    // 완료 화면: 실제 초대 코드와 방으로 가기.
    expect(find.text('함께할 준비가 됐어요!'), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byKey(const Key('createdCode'))).data, 'ABCD2345');
    expect(find.byKey(const Key('copyCode')), findsOneWidget);
    expect(find.byKey(const Key('shareInvite')), findsOneWidget);
    await tester.tap(find.byKey(const Key('goRoom')));
    await tester.pumpAndSettle();
    expect(result, 'room-1');
    // 다음에 쓸 닉네임으로 기억한다.
    expect((await SharedPreferences.getInstance()).getString(kRoomNicknameKey), '명재');
  });

  testWidgets('저장된 닉네임은 한 줄로 보여 주고, 바꾸기를 누르면 고칠 수 있다', (tester) async {
    _tall(tester);
    SharedPreferences.setMockInitialValues({kRoomNicknameKey: '철수'});
    final rooms = _FakeRooms();
    await tester.pumpWidget(_wrap(RoomEntryScreen(rooms: rooms)));
    await tester.pumpAndSettle();
    await _next(tester);
    await _next(tester);
    expect(find.byKey(const Key('nickRow')), findsOneWidget);
    expect(find.widgetWithText(TextField, '이 방에서 쓸 닉네임'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('editNick')));
    await tester.tap(find.byKey(const Key('editNick')));
    await tester.pump();
    expect(tester.widget<TextField>(find.widgetWithText(TextField, '이 방에서 쓸 닉네임')).controller!.text, '철수');
    await tester.ensureVisible(find.widgetWithText(FilledButton, '챌린지 만들기'));
    await tester.tap(find.widgetWithText(FilledButton, '챌린지 만들기'));
    await tester.pumpAndSettle();
    expect(rooms.created, ['철수:before_after']);
  });

  testWidgets('초대 링크로 들어오면 코드가 채워진 참가 화면이 열린다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final rooms = _FakeRooms();
    await tester.pumpWidget(_wrap(RoomEntryScreen(rooms: rooms, inviteCode: 'ABCD2345')));
    await tester.pumpAndSettle();
    expect(find.textContaining('모집 중인 방이에요 · 지금 2명'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, '이 방에서 쓸 닉네임'), '철수');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '참가하기'));
    await tester.pumpAndSettle();
    expect(rooms.joined, ['ABCD2345:철수']);
  });

  testWidgets('참가 실패 이유를 보여 준다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final rooms = _FakeRooms()..joinError = Exception('already_in_room');
    await tester.pumpWidget(_wrap(RoomEntryScreen(rooms: rooms, inviteCode: 'ABCD2345')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '이 방에서 쓸 닉네임'), '철수');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '참가하기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('한 번에 5개까지'), findsOneWidget);
  });

  testWidgets('모집 중인 방은 초대 QR·코드를 보여 주고 혼자서도 시작할 수 있다', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final rooms = _FakeRooms();
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('inviteQr')), findsOneWidget);
    expect(find.text('ABCD2345'), findsOneWidget);
    final start = find.widgetWithText(FilledButton, '혼자 시작 확정');
    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
  });

  testWidgets('진행 중인 방은 H/T·목표를 보여 주고 사진 인증을 저장한다', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 1, active: 3, n0: 4, goal: 7, total: 10);

    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now)));
    await tester.pumpAndSettle();
    expect(find.text('1 / 7'), findsOneWidget);
    expect(find.textContaining('공동 목표까지 6회'), findsOneWidget);
    expect(find.textContaining('참가자가 나가서'), findsOneWidget);

    expect(find.text('오늘 인증하기'), findsOneWidget);
  });

  testWidgets('바다 스킨: 물이 얕으면 수조에 상어가 없다', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    JdColors.use(JdSkin.ocean);
    SeaMotion.enabled = false;
    addTearDown(() {
      JdColors.use(JdSkin.wood);
      SeaMotion.enabled = true;
    });
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 1, active: 2, n0: 2, goal: 7, total: 10);

    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now)));
    await tester.pumpAndSettle();
    expect(find.byType(SeaTank), findsOneWidget);
    expect(find.descendant(of: find.byType(SeaTank), matching: find.byType(SeaShark)), findsNothing);
  });

  testWidgets('바다 스킨: 진행도는 물이 차는 수조, 인증하기는 유리관 버튼으로 보인다', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    JdColors.use(JdSkin.ocean);
    SeaMotion.enabled = false;
    addTearDown(() {
      JdColors.use(JdSkin.wood);
      SeaMotion.enabled = true;
    });
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 3, active: 2, n0: 2, goal: 4, total: 6);

    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now)));
    await tester.pumpAndSettle();
    expect(find.byType(SeaTank), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.descendant(of: find.byType(SeaTank), matching: find.byType(SeaShark)), findsOneWidget);
    expect(find.text('3 / 4'), findsOneWidget);

    final tube = find.widgetWithText(SeaTubeButton, '오늘 인증하기');
    expect(tube, findsOneWidget);
    await tester.tap(tube);
    await tester.pumpAndSettle();
    expect(find.byType(CheckInScreen), findsOneWidget);
  });

  testWidgets('인증 화면: 사진·완료 체크가 있어야 저장되고 압축한 JPEG을 올린다', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final rooms = _FakeRooms();
    final photo = img.encodePng(img.Image(width: 40, height: 30));
    await tester.pumpWidget(_wrap(CheckInScreen(rooms: rooms, roomId: 'room-1', picker: () async => PickedFile(photo, 'a.png'))));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, '사진'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '인증 저장')).onPressed, isNull);
    await tester.ensureVisible(find.text('오늘 5분 정리를 실제로 했어요'));
    await tester.tap(find.text('오늘 5분 정리를 실제로 했어요'));
    await tester.pump();
    await tester.ensureVisible(find.widgetWithText(FilledButton, '인증 저장'));
    await tester.tap(find.widgetWithText(FilledButton, '인증 저장'));
    await tester.pumpAndSettle();
    expect(rooms.uploaded, isNotNull);
    expect(img.decodeJpg(rooms.uploaded!), isNotNull);
  });

  testWidgets('진행 중인 방에 진행도가 보이고, 사진 삭제와 인증 취소는 확인 후 진행된다', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 11, 11);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 1, active: 3, n0: 4, goal: 7, total: 10)
      ..mine = [MyCheckin(date: day, valid: true, hasPhoto: true)];
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now)));
    await tester.pumpAndSettle();

    expect(find.text('1 / 7'), findsOneWidget);
    expect(find.text('14%'), findsOneWidget);
    // 내 인증 관리는 방의 기록 탭에 있다.
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();
    expect(find.text('11/11 인증 완료'), findsOneWidget);

    await tester.tap(find.byTooltip('인증 관리'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('사진 삭제'));
    await tester.pumpAndSettle();
    expect(find.textContaining('완료 체크와 이미 쌓인 진행도는 그대로'), findsOneWidget);
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(rooms.actions, ['photo 11']);
    expect(find.text('사진 삭제됨 · 완료 체크 유지'), findsOneWidget);
    expect(find.text('1 / 7'), findsOneWidget);

    await tester.tap(find.byTooltip('인증 관리'));
    await tester.pumpAndSettle();
    expect(find.text('사진 삭제'), findsNothing);
    await tester.tap(find.text('인증 취소'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('인증 취소하기'));
    await tester.pumpAndSettle();
    expect(rooms.actions, ['photo 11', 'cancel 11']);
    expect(find.text('11/11 인증 취소됨'), findsOneWidget);
    expect(find.byTooltip('인증 관리'), findsNothing);
  });

  testWidgets('내 인증 목록을 못 불러와도 방 진행도는 보인다', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 1, active: 3, n0: 4, goal: 7, total: 10)
      ..failMine = true;
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now)));
    await tester.pumpAndSettle();
    expect(find.text('1 / 7'), findsOneWidget);
    expect(find.text('내 인증'), findsNothing);
  });

  testWidgets('이탈로 요소가 줄어도 정리된 요소는 남는다', (tester) async {
    await tester.pumpWidget(_wrap(const SizedBox(width: 400, child: DeskView(total: 3, tidied: 5))));
    expect(find.bySemanticsLabel('공동 책상, 물건 5개 중 5개 정리됨'), findsOneWidget);
  });

  test('동영상 길이를 MP4·MOV 머리에서 읽고 5초 이상이면 막는다', () {
    expect(mp4DurationSeconds(_fakeMp4(3.2)), closeTo(3.2, 0.01));
    expect(mp4DurationSeconds(_fakeMp4(4.5, version: 1)), closeTo(4.5, 0.01));
    expect(mp4DurationSeconds(Uint8List.fromList(List.filled(100, 0))), isNull);

    final ok = prepareCheckinVideo(_fakeMp4(4.9), 'IMG_0001.MOV');
    expect(ok.ext, 'mov');
    expect(ok.contentType, 'video/quicktime');
    expect(() => prepareCheckinVideo(_fakeMp4(5.0), 'a.mp4'), throwsA(isA<PhotoException>()));
    expect(() => prepareCheckinVideo(_fakeMp4(2), 'a.webm'), throwsA(isA<PhotoException>()));
  });

  testWidgets('기록 방식: 활동에 맞게 추천하고, 직접 고르면 단계를 오가도 그대로 만든다', (tester) async {
    _tall(tester);
    SharedPreferences.setMockInitialValues({kRoomNicknameKey: '명재'});
    final rooms = _FakeRooms();
    await tester.pumpWidget(_wrap(RoomEntryScreen(rooms: rooms)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('kind-reading')));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('mode-result')), matching: find.text('사진·영상 인증')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('mode-beforeAfter')), matching: find.text('전후 비교')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('mode-light')), matching: find.text('간단한 기록')), findsOneWidget);
    // 독서는 사진·영상을 추천한다.
    expect(tester.getSemantics(find.byKey(const Key('mode-result'))).flagsCollection.isSelected, Tristate.isTrue);
    await tester.tap(find.byKey(const Key('mode-light')));
    await tester.pump();

    // 뒤로 가서 활동을 바꿔도 고른 기록 방식은 그대로다.
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    expect(find.text('우리 함께 무엇을 해볼까요?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('kind-tidy')));
    await tester.pump();
    await _next(tester);
    expect(tester.getSemantics(find.byKey(const Key('mode-light'))).flagsCollection.isSelected, Tristate.isTrue);
    await _next(tester);
    await tester.ensureVisible(find.widgetWithText(FilledButton, '챌린지 만들기'));
    await tester.tap(find.widgetWithText(FilledButton, '챌린지 만들기'));
    await tester.pumpAndSettle();
    expect(rooms.created, ['명재:light']);
  });

  testWidgets('가벼운 인증: 한 줄을 적어야 "했어요"를 누를 수 있다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms();
    await tester.pumpWidget(_wrap(CheckInScreen(rooms: rooms, roomId: 'room-1', mode: CheckinMode.light)));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, '했어요');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '서랍 정리 끝');
    await tester.pump();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(rooms.notes, ['서랍 정리 끝']);
    expect(rooms.uploaded, isNull);
  });

  testWidgets('결과 인증: 5초 미만 동영상과 한 줄을 올리고, 5초 이상은 막는다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms();
    var clip = _fakeMp4(6);
    await tester.pumpWidget(_wrap(CheckInScreen(
      rooms: rooms,
      roomId: 'room-1',
      videoPicker: () async => PickedFile(clip, 'clip.mp4'),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('동영상 (5초 미만)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('5초 미만 동영상만'), findsOneWidget);

    clip = _fakeMp4(3);
    await tester.tap(find.text('동영상 (5초 미만)'));
    await tester.pumpAndSettle();
    expect(find.text('동영상 3.0초 선택됨'), findsOneWidget);
    await tester.tap(find.text('소리 포함'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, '한 줄 (선택)'), '책상 위 싹 비움');
    await tester.tap(find.text('오늘 5분 정리를 실제로 했어요'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '인증 저장'));
    await tester.pumpAndSettle();
    expect(rooms.uploadedVideo?.seconds, closeTo(3, 0.01));
    expect(rooms.uploadedVideo?.sound, isTrue);
    expect(rooms.notes, ['책상 위 싹 비움']);
  });

  testWidgets('휴대폰에서는 카메라로 바로 찍은 사진·영상을 올릴 수 있다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms();
    final photo = img.encodePng(img.Image(width: 40, height: 30));
    await tester.pumpWidget(_wrap(CheckInScreen(
      rooms: rooms,
      roomId: 'room-1',
      showCamera: true,
      camera: () async => PickedFile(photo, 'shot.jpg'),
      videoCamera: () async => PickedFile(_fakeMp4(4.8), 'capture.MOV'),
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.text('영상 찍기'));
    await tester.pumpAndSettle();
    expect(find.text('동영상 4.8초 선택됨'), findsOneWidget);

    await tester.tap(find.text('사진 찍기'));
    await tester.pumpAndSettle();
    expect(find.text('동영상 4.8초 선택됨'), findsNothing);
    await tester.tap(find.text('오늘 5분 정리를 실제로 했어요'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '인증 저장'));
    await tester.pumpAndSettle();
    expect(rooms.uploaded, isNotNull);
  });

  testWidgets('바로 찍은 것만 받는 방: 휴대폰에서는 앨범 버튼이 없고, 컴퓨터에서는 그대로 고른다', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_wrap(CheckInScreen(rooms: _FakeRooms(), roomId: 'room-1', showCamera: true, captureOnly: true)));
    await tester.pumpAndSettle();
    expect(find.text('사진 찍기'), findsOneWidget);
    expect(find.text('동영상 (5초 미만)'), findsNothing);
    expect(find.textContaining('바로 찍은 사진·영상만'), findsOneWidget);

    await tester.pumpWidget(_wrap(CheckInScreen(
        key: const ValueKey('pc'), rooms: _FakeRooms(), roomId: 'room-1', showCamera: false, captureOnly: true)));
    await tester.pumpAndSettle();
    expect(find.text('동영상 (5초 미만)'), findsOneWidget);
  });

  testWidgets('세부 설정을 펼쳐 "바로 찍은 사진만 받기"를 켤 수 있고, 요약에도 보인다', (tester) async {
    _tall(tester);
    SharedPreferences.setMockInitialValues({kRoomNicknameKey: '명재'});
    final rooms = _FakeRooms();
    await tester.pumpWidget(_wrap(RoomEntryScreen(rooms: rooms)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('captureOnly')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('details')));
    await tester.tap(find.byKey(const Key('details')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('captureOnly')));
    await tester.tap(find.byKey(const Key('captureOnly')));
    await tester.pump();
    await _next(tester);
    expect(find.text('전후 비교 · 바로 찍기'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, '챌린지 만들기'));
    await tester.tap(find.widgetWithText(FilledButton, '챌린지 만들기'));
    await tester.pumpAndSettle();
    expect(rooms.created, ['captureOnly', '명재:before_after']);
  });

  testWidgets('자르기를 쓸 수 있으면 5초가 넘는 동영상은 앞 4.8초를 바로 잘라 쓰고, 구간을 바꿀 수 있다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms();
    final front = <String>[];
    final picked = <String>[];
    await tester.pumpWidget(_wrap(CheckInScreen(
      rooms: rooms,
      roomId: 'room-1',
      showCamera: false,
      videoPicker: () async => PickedFile(_fakeMp4(12), 'long.MOV', path: '/tmp/long.MOV'),
      autoTrimmer: (file) async {
        front.add(file.path!);
        return _fakeMp4(4.8);
      },
      trimmer: (file) async {
        picked.add(file.path!);
        return _fakeMp4(4.7);
      },
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('동영상'));
    await tester.pumpAndSettle();
    expect(front, ['/tmp/long.MOV']);
    expect(picked, isEmpty);
    expect(find.text('동영상 4.8초 선택됨'), findsOneWidget);
    expect(find.textContaining('5초 미만 동영상만'), findsNothing);

    await tester.tap(find.text('구간 바꾸기'));
    await tester.pumpAndSettle();
    expect(picked, ['/tmp/long.MOV']);
    expect(find.text('동영상 4.7초 선택됨'), findsOneWidget);
  });

  testWidgets('구간 바꾸기를 그만두면 앞 4.8초를 그대로 쓴다', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_wrap(CheckInScreen(
      rooms: _FakeRooms(),
      roomId: 'room-1',
      showCamera: false,
      videoPicker: () async => PickedFile(_fakeMp4(12), 'long.MOV', path: '/tmp/long.MOV'),
      autoTrimmer: (file) async => _fakeMp4(4.8),
      trimmer: (file) async => null,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('동영상'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('구간 바꾸기'));
    await tester.pumpAndSettle();
    expect(find.text('동영상 4.8초 선택됨'), findsOneWidget);
  });

  testWidgets('짧은 동영상은 자르지 않고 구간 바꾸기도 없다', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_wrap(CheckInScreen(
      rooms: _FakeRooms(),
      roomId: 'room-1',
      showCamera: false,
      videoPicker: () async => PickedFile(_fakeMp4(3), 'short.MOV', path: '/tmp/short.MOV'),
      autoTrimmer: (file) async => throw StateError('잘리면 안 됨'),
      trimmer: (file) async => null,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('동영상'));
    await tester.pumpAndSettle();
    expect(find.text('동영상 3.0초 선택됨'), findsOneWidget);
    expect(find.text('구간 바꾸기'), findsNothing);
  });

  testWidgets('컴퓨터에서는 카메라 버튼 없이 앨범에서만 고른다', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_wrap(CheckInScreen(rooms: _FakeRooms(), roomId: 'room-1', showCamera: false)));
    await tester.pumpAndSettle();
    expect(find.text('사진 찍기'), findsNothing);
    expect(find.text('영상 찍기'), findsNothing);
    expect(find.text('동영상 (5초 미만)'), findsOneWidget);
  });

  testWidgets('전후 인증: 전 사진을 올리고, 후 사진을 같은 구도로 맞춰 변화량과 함께 인증한다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms();
    final before = img.encodePng(img.Image(width: 40, height: 30));
    final after = img.encodePng(img.fill(img.Image(width: 40, height: 30), color: img.ColorRgb8(250, 250, 250)));
    var picks = 0;
    await tester.pumpWidget(_wrap(CheckInScreen(
      rooms: rooms,
      roomId: 'room-1',
      mode: CheckinMode.beforeAfter,
      picker: () async => PickedFile(picks++ == 0 ? before : after, 'a.png'),
    )));
    await tester.pumpAndSettle();
    expect(find.text('정리 전 사진'), findsOneWidget);

    await tester.tap(find.text('전 사진 고르기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '전 한 줄 (선택)'), '폭탄 맞은 책상');
    await tester.tap(find.widgetWithText(FilledButton, '전 사진 올리기'));
    await tester.pumpAndSettle();
    expect(rooms.savedBefore, isNotNull);
    expect(find.text('정리 후 사진'), findsOneWidget);
    expect(find.text('폭탄 맞은 책상'), findsOneWidget);

    // 후 사진을 고르면 전 사진을 겹친 구도 맞추기 화면이 뜬다
    await tester.tap(find.text('후 사진 고르기'));
    await tester.pumpAndSettle();
    expect(find.text('같은 구도 맞추기'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '이대로 쓰기'));
    await tester.pumpAndSettle();
    expect(find.text('정리 후 사진'), findsOneWidget);
    expect(find.text('변화 100% · 달라진 게 잘 보여요'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, '후 한 줄 (선택)'), '이제 공부 가능');
    await tester.ensureVisible(find.text('오늘 5분 정리를 실제로 했어요'));
    await tester.tap(find.text('오늘 5분 정리를 실제로 했어요'));
    await tester.pump();
    await tester.ensureVisible(find.widgetWithText(FilledButton, '인증 저장'));
    await tester.tap(find.widgetWithText(FilledButton, '인증 저장'));
    await tester.pumpAndSettle();
    expect(rooms.notes, ['before:폭탄 맞은 책상', '이제 공부 가능']);
    expect(rooms.uploaded, isNotNull);
    expect(rooms.changes, [100]);
    // 구도 맞추기 틀(4:3)로 잘려서 올라간다
    final up = img.decodeImage(rooms.uploaded!)!;
    expect((up.width / up.height - 4 / 3).abs(), lessThan(0.1));
  });

  testWidgets('전후 인증: 전 사진과 거의 같은 후 사진은 인증할 수 없다', (tester) async {
    _tall(tester);
    final photo = img.encodePng(img.Image(width: 40, height: 30));
    final rooms = _FakeRooms()
      ..before = BeforeShot(url: '', note: '아침', bytes: prepareCheckinPhoto(photo));
    await tester.pumpWidget(_wrap(CheckInScreen(
      rooms: rooms,
      roomId: 'room-1',
      mode: CheckinMode.beforeAfter,
      picker: () async => PickedFile(photo, 'a.png'),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('후 사진 고르기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('맞추지 않고 쓰기'));
    await tester.pumpAndSettle();
    expect(find.text('전 사진과 거의 같아요. 다 한 뒤의 모습을 찍어 주세요.'), findsOneWidget);
    await tester.ensureVisible(find.text('오늘 5분 정리를 실제로 했어요'));
    await tester.tap(find.text('오늘 5분 정리를 실제로 했어요'));
    await tester.pump();
    final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, '인증 저장'));
    expect(button.onPressed, isNull);
  });

  testWidgets('장소 인증: 장소 근처인지 확인해야 인증 버튼이 켜진다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..roomPlace = const RoomPlace(name: '헬스장', radius: 150)
      ..placeDistance = 420;
    await tester.pumpWidget(_wrap(CheckInScreen(
      rooms: rooms,
      roomId: 'room-1',
      mode: CheckinMode.light,
      locator: () async => const GeoFix(lat: 37.5, lng: 127.0, accuracy: 12),
    )));
    await tester.pumpAndSettle();
    expect(find.text('장소 인증 · 헬스장'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '스쿼트 3세트');
    await tester.pump();
    FilledButton submit() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, '했어요'));
    expect(submit().onPressed, isNull);

    await tester.tap(find.text('내 위치 확인'));
    await tester.pumpAndSettle();
    expect(find.text('헬스장에서 420m 떨어져 있어요. 150m 안에서 다시 확인해 주세요.'), findsOneWidget);
    expect(submit().onPressed, isNull);

    rooms.placeDistance = 35;
    await tester.tap(find.text('내 위치 확인'));
    await tester.pumpAndSettle();
    expect(find.text('헬스장 확인됐어요 (35m). 30분 안에 인증해 주세요.'), findsOneWidget);
    expect(rooms.placeCalls.last, 'verify 37.5,127.0');
    await tester.tap(find.widgetWithText(FilledButton, '했어요'));
    await tester.pumpAndSettle();
    expect(rooms.notes, ['스쿼트 3세트']);
  });

  testWidgets('장소 인증: 방장은 방 화면에서 지금 위치로 인증 장소를 정한다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 2, active: 2, n0: 2, goal: 4, total: 6);
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    // 진행 중에는 피드를 가리지 않게 더보기 메뉴에서 정한다.
    expect(find.text('장소 인증 (꺼짐)'), findsNothing);
    await tester.tap(find.byKey(const Key('roomMenu')));
    await tester.pumpAndSettle();
    expect(find.text('인증 장소 정하기'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    // 모집 중에는 방장에게 바로 권한다.
    rooms.current = _summary();
    await tester.pumpWidget(_wrap(RoomScreen(key: UniqueKey(), rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    expect(find.text('장소 인증 (꺼짐)'), findsOneWidget);
    expect(find.text('정하기'), findsOneWidget);
  });

  testWidgets('같이 했어요: 함께한 친구를 골라 인증하면 친구에게 수락 요청이 간다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms();
    const friends = [
      RoomMember(nickname: '영희', nicknameNo: 1, isMe: false, isHost: false, checkins: 0),
      RoomMember(nickname: '철수', nicknameNo: 1, isMe: false, isHost: false, checkins: 0),
    ];
    await tester.pumpWidget(_wrap(CheckInScreen(rooms: rooms, roomId: 'room-1', mode: CheckinMode.light, friends: friends)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '같이 산책');
    await tester.tap(find.widgetWithText(FilterChip, '영희'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '했어요'));
    await tester.pumpAndSettle();
    expect(rooms.notes, ['같이 산책']);
    expect(rooms.tagged, ['영희']);
  });

  testWidgets('같이 했어요: 방 화면에서 친구가 보낸 요청을 수락하거나 거절한다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 2, active: 2, n0: 2, goal: 4, total: 6)
      ..invites = [
        TogetherInvite(nickname: '영희', nicknameNo: 1, date: DateTime(2026, 11, 11), media: FeedMedia.none, note: '같이 산책'),
      ];
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    expect(find.text('영희님이 같이 했어요로 나를 불렀어요'), findsOneWidget);
    await tester.tap(find.text('같이 했어요 수락'));
    await tester.pumpAndSettle();
    expect(rooms.answers, ['영희:true']);
    expect(find.text('영희님이 같이 했어요로 나를 불렀어요'), findsNothing);
  });

  testWidgets('장소 정하기 시트: 이름과 거리를 정하고 지금 위치로 저장한다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms();
    await tester.pumpWidget(_wrap(Scaffold(
      body: PlaceSetupSheet(
        rooms: rooms,
        roomId: 'room-1',
        locator: () async => const GeoFix(lat: 37.55, lng: 126.98, accuracy: 9),
      ),
    )));
    await tester.enterText(find.byKey(const Key('placeName')), '학교 도서관');
    await tester.tap(find.text('300m'));
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '이 장소로 정하기')).onPressed, isNull);
    await tester.tap(find.text('지금 위치로'));
    await tester.pumpAndSettle();
    expect(find.text('위치를 잡았어요 (오차 9m)'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '이 장소로 정하기'));
    await tester.pumpAndSettle();
    expect(rooms.placeCalls, ['학교 도서관 37.55,126.98 300']);
  });

  testWidgets('장소 정하기 시트: 그곳에 없어도 검색해서 고른 곳으로 저장한다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms();
    final queries = <String>[];
    await tester.pumpWidget(_wrap(Scaffold(
      body: PlaceSetupSheet(
        rooms: rooms,
        roomId: 'room-1',
        locator: () async => throw LocationException('위치 권한 없음'),
        search: (q) async {
          queries.add(q);
          return const [
            PlaceHit(name: '중앙도서관', address: '중앙도서관, 관악구, 서울', lat: 37.459, lng: 126.951),
            PlaceHit(name: '시립도서관', address: '시립도서관, 중구, 서울', lat: 37.56, lng: 126.97),
          ];
        },
      ),
    )));
    await tester.enterText(find.byKey(const Key('placeSearch')), '중앙도서관');
    await tester.tap(find.byKey(const Key('placeSearchGo')));
    await tester.pumpAndSettle();
    expect(queries, ['중앙도서관']);
    await tester.tap(find.text('중앙도서관').last);
    await tester.pumpAndSettle();
    // 이름 칸이 비어 있으면 고른 곳 이름으로 채운다.
    expect(tester.widget<TextField>(find.byKey(const Key('placeName'))).controller!.text, '중앙도서관');
    expect(find.text('시립도서관'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, '이 장소로 정하기'));
    await tester.pumpAndSettle();
    expect(rooms.placeCalls, ['중앙도서관 37.459,126.951 150']);
  });

  testWidgets('방 만들기 세부 설정에서 장소 인증을 켜고 검색으로 정하면, 방을 만든 뒤 장소도 저장한다', (tester) async {
    _tall(tester);
    SharedPreferences.setMockInitialValues({kRoomNicknameKey: '명재'});
    PlaceSetupSheet.searchOverride =
        (q) async => const [PlaceHit(name: '동네 헬스장', address: '동네 헬스장, 서울', lat: 37.5, lng: 127.0)];
    addTearDown(() => PlaceSetupSheet.searchOverride = null);
    final rooms = _FakeRooms();
    await tester.pumpWidget(_wrap(RoomEntryScreen(rooms: rooms)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();
    // 가벼운 기록 방식에서도 세부 설정에서 장소 인증을 켤 수 있다.
    await tester.ensureVisible(find.byKey(const Key('mode-light')));
    await tester.tap(find.byKey(const Key('mode-light')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('details')));
    await tester.tap(find.byKey(const Key('details')));
    await tester.pump();
    expect(find.byKey(const Key('captureOnly')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('placeOnly')));
    await tester.tap(find.byKey(const Key('placeOnly')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('placeSearch')), '헬스장');
    await tester.tap(find.byKey(const Key('placeSearchGo')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('동네 헬스장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('300m'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '이 장소로 정하기'));
    await tester.pumpAndSettle();
    expect(find.text('동네 헬스장 · 300m 안'), findsOneWidget);
    expect(rooms.placeCalls, isEmpty);
    await _next(tester);
    expect(find.text('동네 헬스장 · 300m 안'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(FilledButton, '챌린지 만들기'));
    await tester.tap(find.widgetWithText(FilledButton, '챌린지 만들기'));
    await tester.pumpAndSettle();
    expect(rooms.created, ['명재:light']);
    expect(rooms.placeCalls, ['동네 헬스장 37.5,127.0 300']);
  });

  testWidgets('방 피드: 전후 카드는 막대를 밀어 비교하고, 걸린 시간과 변화량을 보여 준다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 2, active: 2, n0: 2, goal: 4, total: 6)
      ..feedItems = [
        _feedItem(url: 'https://x/after.jpg', note: '깨끗!', beforeUrl: 'https://x/before.jpg', beforeNote: '엉망'),
        _feedItem(nick: '영희', media: FeedMedia.none, note: '서랍 정리 끝'),
      ];
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now)));
    await tester.pumpAndSettle();

    expect(find.byType(FeedCard), findsNWidgets(2));
    expect(find.text('서랍 정리 끝'), findsWidgets);
    expect(tester.widget<Text>(find.byKey(const Key('beforeNote'))).data, '엉망');
    expect(tester.widget<Text>(find.byKey(const Key('afterNote'))).data, '깨끗!');
    expect(find.text('42분 만에'), findsOneWidget);
    expect(find.text('변화 37%'), findsOneWidget);
    await tester.drag(find.byKey(const Key('beforeAfterSlider')), const Offset(-500, 0));
    await tester.pumpAndSettle();
  });

  testWidgets('방 피드: 같은 장소에서 함께 인증하면 같이 했어요 줄이 보인다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 2, active: 2, n0: 2, goal: 4, total: 6)
      ..feedItems = [
        _feedItem(nick: '영희', media: FeedMedia.none, note: '하체', place: '헬스장', together: ['민지']),
        _feedItem(nick: '태준', media: FeedMedia.none, note: '상체', place: '헬스장'),
      ];
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    expect(find.text('민지와 같이 했어요 · 헬스장'), findsOneWidget);
    expect(find.text('헬스장에서 인증'), findsOneWidget);
  });

  test('걸린 시간 문구', () {
    expect(elapsedLabel(const Duration(seconds: 30)), '1분 안에');
    expect(elapsedLabel(const Duration(minutes: 42)), '42분 만에');
    expect(elapsedLabel(const Duration(hours: 1, minutes: 5)), '1시간 5분 만에');
    expect(elapsedLabel(const Duration(hours: 4, minutes: 5)), '4시간 만에');
  });

  test('전후 변화량: 같은 사진은 0, 밝기만 바뀐 사진도 거의 0, 3분의 1을 치우면 3분의 1쯤', () {
    final base = img.fill(img.Image(width: 64, height: 48), color: img.ColorRgb8(120, 90, 60));
    final same = img.encodeJpg(base);
    final brighter = img.encodeJpg(img.fill(img.Image(width: 64, height: 48), color: img.ColorRgb8(150, 120, 90)));
    final half = img.Image.from(base);
    img.fillRect(half, x1: 0, y1: 0, x2: 20, y2: 47, color: img.ColorRgb8(240, 240, 240));
    expect(changePercent(same, same), 0);
    expect(changePercent(same, brighter), lessThan(minChangePct));
    expect(changePercent(same, img.encodeJpg(half)), inInclusiveRange(25, 45));
  });

  testWidgets('응원: 친구 인증에 👏를 누르면 바로 1이 되고, 내 인증에는 누를 수 없다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 2, active: 2, n0: 2, goal: 4, total: 6)
      ..feedItems = [
        _feedItem(nick: '영희', media: FeedMedia.none, note: '서랍 정리 끝'),
        _feedItem(nick: '명재', media: FeedMedia.none, note: '책상 끝', isMe: true, claps: 2),
      ];
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();

    final friendClap = find.byKey(const Key('reaction-영희#1@2026-11-11-clap'));
    await tester.tap(friendClap);
    await tester.pumpAndSettle();
    expect(rooms.reactions, ['영희:clap']);
    expect(find.descendant(of: friendClap, matching: find.text('1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('reaction-명재#1@2026-11-11-clap')));
    await tester.pumpAndSettle();
    expect(rooms.reactions, ['영희:clap']);
    expect(find.text('친구들이 응원했어요'), findsOneWidget);
  });

  testWidgets('오늘의 콜라주: 모두 인증하면 완료 문구로 바뀐다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 1, active: 2, n0: 2, goal: 4, total: 6)
      ..people = [
        const RoomMember(nickname: '명재', nicknameNo: 1, isMe: true, isHost: true, checkins: 0),
        const RoomMember(nickname: '영희', nicknameNo: 1, isMe: false, isHost: false, checkins: 1),
      ]
      ..feedItems = [_feedItem(nick: '영희', media: FeedMedia.none, note: '서랍 정리 끝')];
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    expect(find.text('오늘 2명 중 1명이 인증했어요'), findsOneWidget);
    // 위쪽 참가자 줄: 오늘 인증한 사람에게 체크가 붙는다.
    expect(find.text('오늘 1/2명'), findsOneWidget);
    expect(find.byKey(const Key('todayDone-영희')), findsOneWidget);
    expect(find.byKey(const Key('todayDone-명재')), findsNothing);
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('day0')), matching: find.text('1/2명')), findsOneWidget);
    expect(find.text('1일차 · 오늘'), findsOneWidget);

    rooms.feedItems = [
      _feedItem(nick: '명재', media: FeedMedia.none, note: '책상 끝', isMe: true),
      ...rooms.feedItems,
    ];
    await tester.tap(find.byKey(const Key('roomMenu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('새로고침'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('피드'));
    await tester.pumpAndSettle();
    expect(find.text('🎉 오늘 모두 인증 완료!'), findsOneWidget);
  });

  testWidgets('자동 새로고침: 친구가 인증하면 피드에 나타나고 알림이 뜬다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 0, active: 2, n0: 2, goal: 4, total: 6);
    await tester.pumpWidget(_wrap(
        RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: const Duration(seconds: 5))));
    await tester.pumpAndSettle();
    expect(find.byType(FeedCard), findsNothing);

    rooms.feedItems = [_feedItem(nick: '영희', media: FeedMedia.none, note: '서랍 정리 끝')];
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump();
    expect(find.byType(FeedCard), findsOneWidget);
    expect(find.text('영희님이 방금 인증했어요! 응원해 주세요 👏'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('모집 중인 방: 친구가 들어오면 새로고침 없이 참가자에 보이고 알림이 뜬다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms();
    await tester.pumpWidget(_wrap(
        RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: const Duration(seconds: 5))));
    await tester.pumpAndSettle();
    expect(find.text('모집 중 · 1/4명'), findsOneWidget);
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();
    expect(find.text('참가자 1명'), findsOneWidget);

    rooms.people = [
      ...rooms.people,
      const RoomMember(nickname: '영희', nicknameNo: 1, isMe: false, isHost: false, checkins: 0),
    ];
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump();
    expect(find.text('참가자 2명'), findsOneWidget);
    expect(find.text('영희님이 방에 들어왔어요! 👋'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('단톡방: 친구 새 메시지가 오면 빨간 숫자가 뜨고, 보고 나오면 사라진다', (tester) async {
    _tall(tester);
    SharedPreferences.setMockInitialValues({});
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 0, active: 2, n0: 2, goal: 4, total: 6);
    final chat = _FakeChat()..add('명재', '안녕', isMe: true);
    await tester.pumpWidget(_wrap(RoomScreen(
        rooms: rooms, roomId: 'room-1', now: () => _now, chat: chat, autoRefresh: const Duration(seconds: 5))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chatUnread')), findsNothing);

    chat
      ..add('영희', '나 인증함')
      ..add('영희', '너도 해');
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('chatUnread')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('chatUnread')), matching: find.text('2')), findsOneWidget);

    // 채팅 탭을 열면 진행도는 한 줄로 줄고, 대화가 보인다.
    await tester.tap(find.text('채팅'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('slimHeader')), findsOneWidget);
    expect(find.text(keepWords('너도 해')), findsOneWidget); // 말풍선은 단어 중간에서 줄이 안 바뀌게 만든 글
    expect(find.byKey(const Key('chatUnread')), findsNothing);
    expect(find.text('오늘 인증하기'), findsNothing);

    // 보고 나오면 다시 세지 않는다.
    await tester.tap(find.text('피드'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('chatUnread')), findsNothing);
    expect(find.byKey(const Key('slimHeader')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('받침에 맞게 을/를을 붙인다', () {
    expect(withObject('책 10쪽 읽기'), '책 10쪽 읽기를');
    expect(withObject('30분 공부'), '30분 공부를');
    expect(withObject('스트레칭'), '스트레칭을');
    expect(withObject('Run'), 'Run를');
  });

  testWidgets('챌린지 커스텀: 활동을 고르면 이름이 채워지고, 직접 만들기는 이름을 적어야 하며, 기간은 1~60일', (tester) async {
    _tall(tester);
    SharedPreferences.setMockInitialValues({kRoomNicknameKey: '명재'});
    final rooms = _FakeRooms();
    await tester.pumpWidget(_wrap(RoomEntryScreen(rooms: rooms)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('독서'));
    await tester.pump();
    expect(find.widgetWithText(TextField, '책 10쪽 읽기'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();

    // 빠른 선택, 직접 설정을 열 때만 늘리고 줄이는 버튼이 보인다.
    expect(find.byTooltip('하루 줄이기'), findsNothing);
    await tester.tap(find.byKey(const Key('days-7')));
    await tester.pump();
    expect(find.byKey(const Key('dateRange')), findsOneWidget);
    await tester.tap(find.byKey(const Key('days-custom')));
    await tester.pump();
    await tester.tap(find.byTooltip('하루 줄이기'));
    await tester.pump();
    await tester.tap(find.byTooltip('하루 줄이기'));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('daysText'))).data, '5일');
    await tester.tap(find.byKey(const Key('days-30')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('days-custom')));
    await tester.pump();
    for (var i = 0; i < 31; i++) {
      await tester.tap(find.byTooltip('하루 늘리기'));
      await tester.pump();
    }
    // 60일보다 늘어나지 않는다.
    expect(tester.widget<Text>(find.byKey(const Key('daysText'))).data, '60일');

    // 1단계로 돌아가 직접 만들기: 이름을 적어야 다음으로 간다. 기간은 그대로 남는다.
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('직접 만들기'));
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '다음')).onPressed, isNull);
    expect(find.text('어떤 챌린지인지 이름을 적어 주세요'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '챌린지 이름'), '물 2L 마시기');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '다음'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('daysText'))).data, '60일');
    for (var i = 0; i < 55; i++) {
      await tester.tap(find.byTooltip('하루 줄이기'));
      await tester.pump();
    }
    await tester.tap(find.byKey(const Key('mode-light')));
    await tester.pump();
    await _next(tester);
    expect(find.text('물 2L 마시기'), findsOneWidget);
    expect(find.text('1인당 4회'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '챌린지 만들기'));
    await tester.pumpAndSettle();
    expect(rooms.created, ['명재:light:custom:물 2L 마시기:5']);
  });

  testWidgets('5일 챌린지 방은 이름과 5일 칸을 보여 주고, 인증 화면도 챌린지 이름을 쓴다', (tester) async {
    _tall(tester);
    final base = _summary(status: RoomStatus.active, earned: 1, active: 2, n0: 2, goal: 8, total: 10);
    final rooms = _FakeRooms()
      ..current = RoomSummary(
        id: base.id,
        status: base.status,
        inviteCode: base.inviteCode,
        isHost: true,
        recruitExpiresAt: base.recruitExpiresAt,
        startsAt: base.startsAt,
        endsAt: base.startsAt!.add(const Duration(days: 5)),
        startCount: 2,
        activeCount: 2,
        totalElements: 10,
        goal: 8,
        earned: 1,
        validCount: 1,
        kind: ChallengeKind.reading,
        title: '책 10쪽 읽기',
        days: 5,
      );
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('roomTitle'))).data, '책 10쪽 읽기');
    expect(tester.widget<Text>(find.byKey(const Key('roomHeaderLine'))).data, '1일차 / 5일 · 참가자 1명');
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('day4')), findsOneWidget);
    // 기록 탭에는 인증 버튼이 없고, 피드로 돌아오면 다시 보인다.
    expect(find.text('오늘 인증하기'), findsNothing);
    await tester.tap(find.text('피드'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('오늘 인증하기'));
    await tester.pumpAndSettle();
    expect(find.text('오늘 인증'), findsOneWidget);
    expect(find.text('오늘 책 10쪽 읽기를 실제로 했어요'), findsOneWidget);
  });

  testWidgets('한 달 챌린지 방은 날짜를 달력처럼 보여 주고, 참가자 인증은 숫자로 보여 준다', (tester) async {
    _tall(tester);
    final base = _summary(status: RoomStatus.active, earned: 1, active: 2, n0: 2, goal: 40, total: 60);
    final rooms = _FakeRooms()
      ..people = [
        const RoomMember(nickname: '명재', nicknameNo: 1, isMe: true, isHost: true, checkins: 1),
        const RoomMember(nickname: '영희', nicknameNo: 1, isMe: false, isHost: false, checkins: 0),
      ]
      ..current = RoomSummary(
        id: base.id,
        status: base.status,
        inviteCode: base.inviteCode,
        isHost: true,
        recruitExpiresAt: base.recruitExpiresAt,
        startsAt: base.startsAt,
        endsAt: base.startsAt!.add(const Duration(days: 30)),
        startCount: 2,
        activeCount: 2,
        totalElements: 60,
        goal: 40,
        earned: 1,
        validCount: 1,
        kind: ChallengeKind.exercise,
        title: '20분 운동하기',
        days: 30,
      );
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('roomTitle'))).data, '20분 운동하기');
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dayGrid')), findsOneWidget);
    expect(find.text('1 / 30'), findsOneWidget);
    expect(find.text('0 / 30'), findsOneWidget);
  });

  testWidgets('공동 목표를 채우면 진행도가 100%가 된다', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 4, active: 2, n0: 2, goal: 4, total: 6);
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now)));
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('4 / 4'), findsOneWidget);
    expect(find.text('공동 목표 달성! 배지를 받았어요'), findsOneWidget);
  });

  test('한국 시간 18시부터는 내일부터를 권한다', () {
    expect(suggestTomorrow(DateTime.utc(2026, 11, 2, 8, 59)), isFalse); // 17:59 KST
    expect(suggestTomorrow(DateTime.utc(2026, 11, 2, 9)), isTrue); // 18:00 KST
    expect(suggestTomorrow(DateTime.utc(2026, 11, 2, 15)), isFalse); // 00:00 KST
  });

  testWidgets('시작 확정 때 오늘부터/내일부터를 고를 수 있다', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final rooms = _FakeRooms()
      ..current = _summary(active: 2)
      ..people = const [
        RoomMember(nickname: '명재', nicknameNo: 1, isMe: true, isHost: true, checkins: 0),
        RoomMember(nickname: '친구', nicknameNo: 1, isMe: false, isHost: false, checkins: 0),
      ];
    final evening = DateTime.utc(2026, 11, 11, 11); // 20:00 KST
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => evening, autoRefresh: null)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('이 인원으로 시작 확정'));
    await tester.pumpAndSettle();
    expect(find.textContaining('내일부터를 추천해요'), findsOneWidget);
    await tester.tap(find.byKey(const Key('startTomorrow')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('startConfirm')));
    await tester.pumpAndSettle();
    expect(find.text('확정했어요! 내일 0시에 시작해요'), findsOneWidget);

    await tester.tap(find.text('이 인원으로 시작 확정'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('startToday')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('startConfirm')));
    await tester.pumpAndSettle();
    expect(rooms.starts, [true, false]);
  });

  testWidgets('끝난 방: 같은 친구들과 다시 하기는 지난 설정을 채워 두고, 고친 값으로 다음 회차를 만든다', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final rooms = _FakeRooms()
      ..current = RoomSummary(
        id: 'room-1',
        status: RoomStatus.finished,
        inviteCode: 'ABCD2345',
        isHost: false,
        recruitExpiresAt: _now.subtract(const Duration(days: 9)),
        startsAt: _now.subtract(const Duration(days: 6)),
        endsAt: _now.subtract(const Duration(days: 1)),
        startCount: 2,
        activeCount: 2,
        totalElements: 6,
        goal: 6,
        earned: 5,
        validCount: 5,
        checkinMode: CheckinMode.light,
        kind: ChallengeKind.reading,
        title: '책 10쪽 읽기',
        days: 5,
      );
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    expect(find.text('5일 챌린지 끝 · 참가자 1명'), findsOneWidget);

    await tester.tap(find.text('같은 친구들과 다시 하기'));
    await tester.pumpAndSettle();
    expect(find.byType(RoomEntryScreen), findsOneWidget);
    // 지난 설정과 닉네임이 채워져 있고, 코드로 참가 칸은 없다.
    expect(find.text('코드로 참가'), findsNothing);
    // 지난 설정 그대로 확인 화면부터. 고치려면 뒤로 간다.
    expect(find.text('이대로 함께 시작할까요?'), findsOneWidget);
    expect(find.byKey(const Key('nickRow')), findsOneWidget);
    await tester.tap(find.byTooltip('뒤로'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('daysText'))).data, '5일');
    await tester.tap(find.byTooltip('하루 늘리기'));
    await tester.pump();
    await _next(tester);
    await tester.tap(find.widgetWithText(FilledButton, '다시 하기'));
    await tester.pumpAndSettle();
    expect(rooms.restarted, ['room-1:명재:light:reading:책 10쪽 읽기:6']);
    expect(find.byType(RoomEntryScreen), findsNothing);
  });

  testWidgets('다음 회차가 이미 열렸으면 그 방으로 가는 버튼과 회차가 보인다', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.finished, earned: 3, active: 2, n0: 2, goal: 4, total: 6)
      ..roundInfo = const RoomRound(round: 2, nextRoomId: 'room-3');
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-2', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    expect(find.textContaining('2회차 · '), findsOneWidget);
    expect(find.text('3회차 방으로 가기'), findsOneWidget);
    expect(find.text('같은 친구들과 다시 하기'), findsNothing);
  });

  testWidgets('기록 탭: 챌린지 칸에서 지난 챌린지를 모두 보고, 누르면 그 방을 연다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final opened = <String>[];
    await tester.pumpWidget(_wrap(RecordsScreen(
      repository: LocalRecordRepository(),
      loadChallenges: () async => [
        const ChallengeHistory(
            id: 'r2', round: 2, status: RoomStatus.recruiting, kind: ChallengeKind.reading,
            title: '책 10쪽 읽기', days: 5, earned: 0, memberCount: 2),
        ChallengeHistory(
            id: 'r1', round: 1, status: RoomStatus.active, kind: ChallengeKind.reading,
            title: '책 10쪽 읽기', days: 5, startsAt: DateTime(2026, 11, 1), endsAt: DateTime(2026, 11, 6),
            goal: 6, earned: 6, goalReachedAt: DateTime(2026, 11, 5), memberCount: 2),
      ],
      onOpenChallenge: (id) async => opened.add(id),
    )));
    await tester.pumpAndSettle();
    // 보관함의 챌린지 기록 칸에 실제 개수가 보이고, 누르면 목록이 열린다.
    await tester.scrollUntilVisible(find.byKey(const Key('openChallenges')), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const Key('openChallenges')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('openChallenges')), matching: find.text('2개')), findsOneWidget);
    await tester.tap(find.byKey(const Key('openChallenges')));
    await tester.pumpAndSettle();
    expect(find.text('2회차 · 5일 책 10쪽 읽기'), findsOneWidget);
    expect(find.text('5일 책 10쪽 읽기'), findsOneWidget);
    expect(find.text('목표 달성'), findsOneWidget);
    expect(find.text('친구 모집 중'), findsOneWidget);
    await tester.tap(find.text('5일 책 10쪽 읽기'));
    await tester.pumpAndSettle();
    expect(opened, ['r1']);
  });

  testWidgets('기록 탭: 사진을 남긴 미션 기록을 누르면 사진을 크게 본다', (tester) async {
    _tall(tester);
    SharedPreferences.setMockInitialValues({});
    final repo = LocalRecordRepository();
    final jpeg = img.encodeJpg(img.Image(width: 8, height: 8));
    final now = DateTime.now();
    await repo.add(MissionRecord(
        id: 'p1', missionId: 'discovery', startedAt: now, completedAt: now, theme: 'green', memo: '공원 나무', photo: base64Encode(jpeg)));
    await tester.pumpWidget(_wrap(RecordsScreen(repository: repo)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recordPhotoLarge')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('recordPhoto-p1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recordPhotoLarge')), findsOneWidget);
    expect(find.text('공원 나무'), findsNWidgets(2));
    await tester.tap(find.byTooltip('닫기'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recordPhotoLarge')), findsNothing);
  });

  testWidgets('방 목록에서 받아 둔 정보가 있으면 서버 답을 기다리지 않고 방을 바로 보여 준다', (tester) async {
    _tall(tester);
    final slow = Completer<void>();
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 0, active: 2, n0: 2, goal: 4, total: 6)
      ..slow = slow.future;
    final cached = JoinedRoom('room-1', rooms.current, rooms.people);
    await tester.pumpWidget(_wrap(RoomScreen(
        rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null, chat: _FakeChat(), cached: cached)));
    await tester.pump();
    // 서버는 아직 답하지 않았지만 제목과 참가자 줄은 이미 보인다.
    expect(find.byKey(const Key('roomTitle')), findsOneWidget);
    expect(find.byKey(const Key('roomHeaderLine')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsWidgets); // 피드만 불러오는 중
    // 방 상태를 아니까 요약을 기다리지 않고 피드도 같이 보냈다.
    expect(rooms.calls, containsAll(['summary', 'members', 'feed', 'round', 'place']));
    slow.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('feedLoading')), findsNothing);
    expect(find.text('아직 인증이 없어요. 첫 인증을 올려 보세요!'), findsOneWidget);
  });

  testWidgets('실시간 연결이 살아 있으면 5초마다는 방 요약·참가자·피드만 확인하고, 인증 소식이 오면 바로 전부 받는다',
      (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 0, active: 2, n0: 2, goal: 4, total: 6);
    final chat = _FakeChat()..live = true;
    await tester.pumpWidget(_wrap(RoomScreen(
        rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: const Duration(seconds: 5), chat: chat)));
    await tester.pumpAndSettle();
    rooms.calls.clear();
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(rooms.calls..sort(), ['feed', 'members', 'summary']);

    rooms.calls.clear();
    rooms.feedItems = [_feedItem(nick: '영희', media: FeedMedia.none, note: '서랍 정리 끝')];
    chat.onCheckin!();
    await tester.pump();
    await tester.pump();
    expect(rooms.calls, containsAll(['summary', 'members', 'feed', 'round', 'place']));
    expect(find.text('영희님이 방금 인증했어요! 응원해 주세요 👏'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('방 화면이 다른 화면에 덮여 있는 동안은 자동 새로고침을 쉬고, 돌아오면 바로 한 번 받는다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 0, active: 2, n0: 2, goal: 4, total: 6);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
        navigatorKey: key,
        home: RoomScreen(
            rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: const Duration(seconds: 5), chat: _FakeChat())));
    await tester.pumpAndSettle();
    key.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('위 화면'))));
    await tester.pumpAndSettle();
    rooms.calls.clear();
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 5));
    expect(rooms.calls, isEmpty);

    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(rooms.calls, contains('summary'));
    await tester.pumpWidget(const SizedBox());
  });

  test('같은 요청은 동시에 한 번만 나가고, 도는 중에 또 부르면 끝난 뒤 한 번 더 한다', () async {
    var runs = 0;
    final gate = Completer<void>();
    final flight = SingleFlight(() async {
      runs++;
      if (runs == 1) await gate.future;
    });
    final a = flight();
    final b = flight();
    final c = flight();
    expect(runs, 1);
    gate.complete();
    await Future.wait([a, b, c]);
    expect(runs, 2);
    expect(flight.running, isFalse);
  });

  test('기록 저장소: 저장된 글이 그대로면 다시 풀지 않고 같은 목록을 돌려준다', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = LocalRecordRepository();
    await repo.add(MissionRecord(
        id: 'r1', missionId: 'water', startedAt: DateTime.utc(2026, 11, 11), completedAt: DateTime.utc(2026, 11, 11)));
    final first = await repo.loadAll();
    final second = await repo.loadAll();
    expect(identical(first, second), isTrue);
    await repo.add(MissionRecord(
        id: 'r2', missionId: 'water', startedAt: DateTime.utc(2026, 11, 12), completedAt: DateTime.utc(2026, 11, 12)));
    final third = await repo.loadAll();
    expect(identical(first, third), isFalse);
    expect(third.map((r) => r.id), ['r2', 'r1']);
  });

  testWidgets('같은 실시간 인증 소식이 여러 번 겹쳐 와도 서버에는 한 번, 끝난 뒤 한 번만 더 묻는다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 0, active: 2, n0: 2, goal: 4, total: 6);
    final chat = _FakeChat()..live = true;
    await tester.pumpWidget(_wrap(RoomScreen(
        rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: const Duration(seconds: 5), chat: chat)));
    await tester.pumpAndSettle();
    rooms.calls.clear();
    final slow = Completer<void>();
    rooms.slowFeed = slow.future;
    for (var i = 0; i < 5; i++) {
      chat.onCheckin!();
    }
    await tester.pump();
    expect(rooms.calls.where((c) => c == 'summary').length, 1);
    rooms.slowFeed = null;
    slow.complete();
    await tester.pumpAndSettle();
    // 도는 중에 온 소식 네 번은 한 번으로 모여, 끝난 뒤 딱 한 번 더 받는다.
    expect(rooms.calls.where((c) => c == 'summary').length, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('늦게 도착한 오래된 피드 응답이 방금 누른 응원을 덮어쓰지 않는다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 0, active: 2, n0: 2, goal: 4, total: 6)
      ..feedItems = [_feedItem(nick: '영희', media: FeedMedia.none, note: '서랍 정리 끝')];
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    final item = rooms.feedItems.single;

    // 피드 요청이 도는 동안(응원 전 피드) 응원을 누른다.
    final slow = Completer<void>();
    rooms.slowFeed = slow.future;
    await tester.tap(find.byTooltip('더보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('새로고침'));
    await tester.pump();
    await tester.tap(find.byKey(Key('reaction-${item.key}-clap')));
    await tester.pump();
    // 서버에는 응원이 반영됐다.
    rooms.feedItems = [item.withReaction(Reaction.clap, true)];
    rooms.slowFeed = null;
    slow.complete();
    await tester.pumpAndSettle();
    expect(rooms.reactions, ['영희:clap']);
    final shown = tester.widget<FeedCard>(find.byType(FeedCard)).item;
    expect(shown.myClap, isTrue);
    expect(shown.claps, 1);
  });

  testWidgets('서버 값이 그대로면 피드 카드와 진행도를 다시 만들지 않는다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 0, active: 2, n0: 2, goal: 4, total: 6)
      ..feedItems = [_feedItem(nick: '영희', media: FeedMedia.none, note: '서랍 정리 끝')];
    await tester.pumpWidget(_wrap(RoomScreen(
        rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: const Duration(seconds: 5), chat: _FakeChat())));
    await tester.pumpAndSettle();
    final before = tester.widget<FeedCard>(find.byType(FeedCard));
    // 같은 내용을 새 객체로 돌려줘도 같은 것으로 본다.
    rooms.feedItems = [_feedItem(nick: '영희', media: FeedMedia.none, note: '서랍 정리 끝')];
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(rooms.calls.where((c) => c == 'summary').length, greaterThanOrEqualTo(2));
    expect(identical(tester.widget<FeedCard>(find.byType(FeedCard)), before), isTrue);

    // 응원 숫자가 바뀌면 그 카드만 새로 그린다.
    rooms.feedItems = [_feedItem(nick: '영희', media: FeedMedia.none, note: '서랍 정리 끝', claps: 2)];
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(identical(tester.widget<FeedCard>(find.byType(FeedCard)), before), isFalse);
    expect(tester.widget<FeedCard>(find.byType(FeedCard)).item.claps, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('채팅 탭을 떠나 있는 동안은 단톡방이 묻지 않고, 돌아오면 놓친 것을 바로 받는다 (탭을 빠르게 오가도)',
      (tester) async {
    _tall(tester);
    SharedPreferences.setMockInitialValues({});
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 0, active: 2, n0: 2, goal: 4, total: 6);
    final chat = _FakeChat()..live = true;
    await tester.pumpWidget(_wrap(RoomScreen(
        rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: const Duration(seconds: 5), chat: chat)));
    await tester.pumpAndSettle();
    // 한 번 채팅을 열어 본 뒤, 빠르게 채팅 ↔ 피드를 여러 번 오가다 피드에 머문다.
    await tester.tap(find.text('채팅'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('채팅'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('피드'));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(chat.reactionListeners, hasLength(1)); // 단톡방 하나만 구독(탭을 오가도 새로 만들지 않음)
    expect(find.byKey(const Key('slimHeader')), findsNothing); // 마지막에 고른 피드 탭이 보인다
    final calls = chat.reactionCalls;
    final feedCalls = rooms.calls.where((c) => c == 'feed').length;

    // 피드 탭에 있는 동안 실시간 소식이 와도, 주기 확인 시간이 지나도 단톡방은 묻지 않는다.
    chat.reactionListeners.single();
    chat.checkinListeners.last();
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(chat.reactionCalls, calls);

    // 채팅 탭으로 돌아오면 놓친 것을 바로 받는다.
    await tester.tap(find.text('채팅'));
    await tester.pumpAndSettle();
    expect(chat.reactionCalls, greaterThan(calls));
    expect(rooms.calls.where((c) => c == 'feed').length, greaterThan(feedCalls));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('내 인증 내역을 못 받으면 "오늘 인증하기"로 잘못 보이지 않고 다시 불러오기를 보여 준다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 0, active: 2, n0: 2, goal: 4, total: 6)
      ..failMine = true;
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    expect(find.text('오늘 인증하기'), findsNothing);
    expect(find.byKey(const Key('mineRetry')), findsOneWidget);

    rooms.failMine = false;
    await tester.tap(find.byKey(const Key('mineRetry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mineRetry')), findsNothing);
    expect(find.text('오늘 인증하기'), findsOneWidget);
  });

  testWidgets('피드가 길면 처음에는 몇 장만 만들고, 내려가면 더 붙인다', (tester) async {
    _tall(tester);
    final rooms = _FakeRooms()
      ..current = _summary(status: RoomStatus.active, earned: 0, active: 2, n0: 2, goal: 4, total: 6)
      ..feedItems = [
        for (var i = 0; i < 25; i++) _feedItem(nick: '친구$i', media: FeedMedia.none, note: '메모 $i'),
      ];
    await tester.pumpWidget(_wrap(RoomScreen(rooms: rooms, roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();
    expect(find.text('메모 0'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('메모 24'), 400, scrollable: find.byType(Scrollable).first);
    expect(find.text('메모 24'), findsOneWidget);
  });
}
