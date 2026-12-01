import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 방 한 사람의 프로필 사진. [url]이 null이면 사진이 없다.
class MemberPhoto {
  const MemberPhoto({required this.nickname, required this.nicknameNo, required this.isMe, this.url, this.roomOnly = false});

  final String nickname;
  final int nicknameNo;
  final bool isMe;
  final String? url;

  /// 이 방에서만 쓰는 사진인지. false면 기본 사진이거나 사진이 없다.
  final bool roomOnly;
}

/// 프로필 사진을 서버에 두고 읽는 곳. 테스트에서는 가짜로 바꿔 끼운다.
abstract class ProfilePhotoBackend {
  /// 내 기본 프로필 사진 주소. 없으면 null.
  Future<String?> myPhotoUrl();

  /// 기본 프로필 사진을 바꾼다. [jpeg]가 null이면 지운다.
  Future<void> setMyPhoto(Uint8List? jpeg);

  /// 방 사람들의 사진. 방 사진이 없으면 기본 사진이 들어 있다.
  Future<List<MemberPhoto>> roomPhotos(String roomId);

  /// 이 방에서만 쓸 사진을 바꾼다. [jpeg]가 null이면 기본 사진으로 돌아간다.
  Future<void> setRoomPhoto(String roomId, Uint8List? jpeg);
}

/// 화면 곳곳의 프로필 동그라미가 같이 쓰는 사진 목록. 사진을 바꾸면 모두 다시 그린다.
class ProfilePhotos extends ChangeNotifier {
  ProfilePhotos(this.backend, {this.maxAge = const Duration(minutes: 2), DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  /// 앱 전체에서 쓰는 하나. 서버에 연결하지 못했으면 null이고, 그러면 첫 글자만 보여 준다.
  static ProfilePhotos? instance;

  /// 사진 주소를 그림으로 바꾼다. 테스트에서는 기기 안의 그림으로 바꿔 끼운다.
  static ImageProvider Function(String url) imageFor = NetworkImage.new;

  final ProfilePhotoBackend backend;

  /// 방 사진 목록을 이 시간 동안은 다시 불러오지 않는다.
  final Duration maxAge;
  final DateTime Function() _clock;

  final _rooms = <String, (List<MemberPhoto>, DateTime)>{};
  final _loading = <String>{};
  String? _myUrl;
  bool _myLoaded = false;

  /// 방 [roomId]에서 그 사람의 사진 주소. 아직 모르면 null.
  /// [nicknameNo]를 모르면 같은 닉네임 중 첫 사람.
  String? urlFor(String roomId, String nickname, [int? nicknameNo]) {
    for (final p in _rooms[roomId]?.$1 ?? const <MemberPhoto>[]) {
      if (p.nickname == nickname && (nicknameNo == null || p.nicknameNo == nicknameNo)) return p.url;
    }
    return null;
  }

  /// 이 방에서 내 사진.
  MemberPhoto? mineIn(String roomId) => _rooms[roomId]?.$1.where((p) => p.isMe).firstOrNull;

  /// 내 기본 프로필 사진 주소.
  String? get myUrl => _myUrl;
  bool get myLoaded => _myLoaded;

  /// 방 사진 목록이 없거나 오래됐으면 불러온다. 화면을 그리는 중에 불러도 된다.
  void ensure(String roomId) {
    final cached = _rooms[roomId];
    if (cached != null && _clock().difference(cached.$2) < maxAge) return;
    refresh(roomId);
  }

  /// 방 사진 목록을 다시 불러온다. 실패하면 있던 목록을 그대로 둔다.
  Future<void> refresh(String roomId) async {
    if (!_loading.add(roomId)) return;
    try {
      final list = await backend.roomPhotos(roomId);
      _rooms[roomId] = (list, _clock());
      notifyListeners();
    } catch (_) {
      // 서버에 함수가 아직 없거나 연결이 끊겼으면 첫 글자로 보여 준다. 잠시 뒤 다시 시도한다.
      _rooms[roomId] = (_rooms[roomId]?.$1 ?? const [], _clock());
    } finally {
      _loading.remove(roomId);
    }
  }

  /// 내 기본 사진을 한 번 불러온다.
  Future<void> ensureMine() async {
    if (_myLoaded || !_loading.add('')) return;
    try {
      _myUrl = await backend.myPhotoUrl();
      _myLoaded = true;
      notifyListeners();
    } catch (_) {
    } finally {
      _loading.remove('');
    }
  }

  Future<void> setMine(Uint8List? jpeg) async {
    await backend.setMyPhoto(jpeg);
    _myLoaded = false;
    await ensureMine();
    // 기본 사진을 쓰는 방들도 바뀌었으니 다음에 볼 때 다시 불러온다.
    final ids = _rooms.keys.toList();
    _rooms.clear();
    for (final id in ids) {
      await refresh(id);
    }
    notifyListeners();
  }

  Future<void> setRoom(String roomId, Uint8List? jpeg) async {
    await backend.setRoomPhoto(roomId, jpeg);
    _rooms.remove(roomId);
    await refresh(roomId);
    notifyListeners();
  }

  /// 로그아웃하면 다른 계정의 사진이 남지 않게 비운다.
  void clear() {
    _rooms.clear();
    _myUrl = null;
    _myLoaded = false;
    notifyListeners();
  }
}

class SupabaseProfilePhotoBackend implements ProfilePhotoBackend {
  SupabaseClient get _db => Supabase.instance.client;
  StorageFileApi get _bucket => _db.storage.from('avatars');

  final _urlCache = <String, (String, DateTime)>{};

  /// 같은 파일이면 50분 동안 같은 주소를 써서 사진을 다시 받지 않게 한다.
  Future<Map<String, String>> _urls(Iterable<String> paths) async {
    final now = DateTime.now();
    _urlCache.removeWhere((_, v) => now.isAfter(v.$2));
    final missing = paths.where((p) => !_urlCache.containsKey(p)).toSet().toList();
    if (missing.isNotEmpty) {
      for (final s in await _bucket.createSignedUrlsResult(missing, 3600)) {
        if (s is SignedUrlSuccess) _urlCache[s.path] = (s.signedUrl, now.add(const Duration(minutes: 50)));
      }
    }
    return {for (final p in paths) if (_urlCache[p] != null) p: _urlCache[p]!.$1};
  }

  /// 내 폴더에 겹치지 않는 이름으로 올리고 경로를 돌려준다.
  Future<String> _upload(Uint8List jpeg) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) throw StateError('not_signed_in');
    final rand = Random.secure().nextInt(1 << 32).toRadixString(36);
    final path = '$uid/${DateTime.now().millisecondsSinceEpoch}_$rand.jpg';
    await _bucket.uploadBinary(path, jpeg, fileOptions: const FileOptions(contentType: 'image/jpeg'));
    return path;
  }

  /// 서버가 '이제 안 쓰는 파일'이라고 돌려준 경로를 지운다. 실패해도 보이지 않을 뿐이다.
  Future<void> _removeUnused(dynamic old) async {
    if (old is! String) return;
    try {
      await _bucket.remove([old]);
    } catch (_) {}
  }

  /// 올린 뒤 서버에 경로를 적는다. 적지 못하면 방금 올린 파일을 지운다.
  Future<void> _save(Uint8List? jpeg, Future<dynamic> Function(String? path) write) async {
    final path = jpeg == null ? null : await _upload(jpeg);
    final dynamic old;
    try {
      old = await write(path);
    } catch (_) {
      if (path != null) await _removeUnused(path);
      rethrow;
    }
    await _removeUnused(old);
  }

  @override
  Future<String?> myPhotoUrl() async {
    final path = await _db.rpc('my_profile_photo') as String?;
    if (path == null) return null;
    return (await _urls([path]))[path];
  }

  @override
  Future<void> setMyPhoto(Uint8List? jpeg) async {
    await _save(jpeg, (path) => _db.rpc('set_profile_photo', params: {'p': path}));
  }

  @override
  Future<List<MemberPhoto>> roomPhotos(String roomId) async {
    final rows = (await _db.rpc('room_photos', params: {'r': roomId}) as List).cast<Map<String, dynamic>>();
    final urls = await _urls([for (final r in rows) if (r['photo_path'] != null) r['photo_path'] as String]);
    return [
      for (final r in rows)
        MemberPhoto(
          nickname: r['nickname'] as String,
          nicknameNo: r['nickname_no'] as int,
          isMe: r['is_me'] as bool? ?? false,
          url: urls[r['photo_path']],
          roomOnly: r['room_only'] as bool? ?? false,
        ),
    ];
  }

  @override
  Future<void> setRoomPhoto(String roomId, Uint8List? jpeg) async {
    await _save(jpeg, (path) => _db.rpc('set_room_photo', params: {'r': roomId, 'p': path}));
  }
}
