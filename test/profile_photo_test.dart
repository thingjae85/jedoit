import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:jeoduit/models/room.dart';
import 'package:jeoduit/screens/room_screen.dart';
import 'package:jeoduit/services/profile_photos.dart';
import 'package:jeoduit/services/room_service.dart';
import 'package:jeoduit/utils/photo.dart';
import 'package:jeoduit/widgets/jd_widgets.dart';
import 'package:jeoduit/widgets/profile_photo.dart';

final _now = DateTime.utc(2026, 11, 11, 3);

class _FakeBackend implements ProfilePhotoBackend {
  String? mine;
  final room = <String, String?>{}; // 방 ID → 내가 이 방에서만 쓰는 사진
  final calls = <String>[];
  var loads = 0;

  @override
  Future<String?> myPhotoUrl() async => mine;

  @override
  Future<void> setMyPhoto(Uint8List? jpeg) async {
    calls.add('mine:${jpeg?.length}');
    mine = jpeg == null ? null : 'mine.jpg';
  }

  @override
  Future<List<MemberPhoto>> roomPhotos(String roomId) async {
    loads++;
    final own = room[roomId];
    return [
      MemberPhoto(nickname: '명재', nicknameNo: 1, isMe: true, url: own ?? mine, roomOnly: own != null),
      const MemberPhoto(nickname: '철수', nicknameNo: 1, isMe: false, url: 'friend.jpg'),
    ];
  }

  @override
  Future<void> setRoomPhoto(String roomId, Uint8List? jpeg) async {
    calls.add('$roomId:${jpeg?.length}');
    room[roomId] = jpeg == null ? null : '$roomId.jpg';
  }
}

class _Rooms implements RoomService {
  @override
  Future<RoomSummary> summary(String roomId) async => RoomSummary(
        id: roomId,
        status: RoomStatus.recruiting,
        inviteCode: 'ABCD2345',
        isHost: true,
        recruitExpiresAt: _now.add(const Duration(hours: 20)),
        activeCount: 1,
        totalElements: 3,
        earned: 0,
        validCount: 0,
      );

  @override
  Future<List<RoomMember>> members(String roomId) async =>
      const [RoomMember(nickname: '명재', nicknameNo: 1, isMe: true, isHost: true, checkins: 0)];

  @override
  Future<RoomRound> round(String roomId) async => const RoomRound();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Uint8List _photo(int w, int h) => img.encodePng(img.Image(width: w, height: h));

void main() {
  tearDown(() => ProfilePhotos.instance = null);

  test('프로필 사진은 가운데를 정사각형으로 잘라 작게 줄인다', () {
    final out = prepareProfilePhoto(_photo(1200, 800));
    final decoded = img.decodeJpg(out)!;
    expect(decoded.width, profilePhotoSize);
    expect(decoded.height, profilePhotoSize);
    expect(out.length, lessThan(50 * 1024));
    expect(() => prepareProfilePhoto(Uint8List.fromList([1, 2, 3])), throwsA(isA<PhotoException>()));
  });

  test('방 사진이 없으면 기본 사진, 방에서 고르면 그 방에서만 바뀐다', () async {
    final backend = _FakeBackend()..mine = 'mine.jpg';
    final photos = ProfilePhotos(backend);
    await photos.refresh('a');
    await photos.refresh('b');
    expect(photos.urlFor('a', '명재', 1), 'mine.jpg');
    expect(photos.urlFor('a', '철수'), 'friend.jpg');

    await photos.setRoom('a', Uint8List(3));
    expect(photos.urlFor('a', '명재', 1), 'a.jpg');
    expect(photos.mineIn('a')!.roomOnly, isTrue);
    expect(photos.urlFor('b', '명재', 1), 'mine.jpg');

    await photos.setRoom('a', null);
    expect(photos.urlFor('a', '명재', 1), 'mine.jpg');
    expect(photos.mineIn('a')!.roomOnly, isFalse);
  });

  test('기본 사진을 지우면 방 사진을 고르지 않은 방은 첫 글자로 돌아간다', () async {
    final backend = _FakeBackend()..mine = 'mine.jpg';
    backend.room['a'] = 'a.jpg';
    final photos = ProfilePhotos(backend);
    await photos.refresh('a');
    await photos.refresh('b');
    await photos.setMine(null);
    expect(photos.myUrl, isNull);
    expect(photos.urlFor('a', '명재', 1), 'a.jpg');
    expect(photos.urlFor('b', '명재', 1), isNull);
  });

  test('방 사진 목록은 잠시 동안 다시 불러오지 않는다', () async {
    var now = DateTime(2026, 11, 30, 9);
    final backend = _FakeBackend();
    final photos = ProfilePhotos(backend, clock: () => now);
    await photos.refresh('a');
    photos.ensure('a');
    await Future<void>.delayed(Duration.zero);
    expect(backend.loads, 1);
    now = now.add(const Duration(minutes: 3));
    photos.ensure('a');
    await Future<void>.delayed(Duration.zero);
    expect(backend.loads, 2);
  });

  testWidgets('방 참가자 목록에서 내 사진을 눌러 이 방에서만 쓸 사진을 고른다', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final backend = _FakeBackend();
    ProfilePhotos.instance = ProfilePhotos(backend);
    pickProfilePhoto = () async => _photo(400, 300);

    await tester.pumpWidget(MaterialApp(
        home: RoomScreen(rooms: _Rooms(), roomId: 'room-1', now: () => _now, autoRefresh: null)));
    await tester.pumpAndSettle();

    // 참가자 목록은 방의 기록 탭에 있다.
    await tester.tap(find.text('기록'));
    await tester.pumpAndSettle();
    final camera = find.descendant(of: find.bySemanticsLabel(RegExp('이 방 프로필 사진 바꾸기')), matching: find.byIcon(Icons.photo_camera_outlined));
    expect(find.text('참가자 1명'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('이 방 프로필 사진 바꾸기')), findsOneWidget);
    await tester.tap(camera);
    await tester.pumpAndSettle();
    expect(find.text('아직 사진이 없어서 닉네임 첫 글자가 보여요.'), findsOneWidget);
    expect(find.text('기본 프로필 사진 쓰기'), findsNothing);

    await tester.runAsync(() async {
      await tester.tap(find.text('이 방에서만 쓸 사진 고르기'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(backend.calls.single, startsWith('room-1:'));
    expect(find.text('이 방 프로필 사진을 바꿨어요.'), findsOneWidget);
    expect(ProfilePhotos.instance!.mineIn('room-1')!.roomOnly, isTrue);

    await tester.tap(camera);
    await tester.pumpAndSettle();
    await tester.tap(find.text('기본 프로필 사진 쓰기'));
    await tester.pumpAndSettle();
    expect(backend.calls.last, 'room-1:null');
  });

  testWidgets('서버가 없으면 기본 도트 그림만 보여 준다', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: FriendAvatar(name: '철수', index: 0, roomId: 'a')));
    expect(find.text('철'), findsNothing);
    final face = tester.widget<Image>(find.descendant(of: find.byType(FriendAvatar), matching: find.byType(Image)));
    expect((face.image as AssetImage).assetName, 'assets/avatars/tree_0.png');
  });
}
