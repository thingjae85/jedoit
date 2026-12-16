import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/profile_photos.dart';
import '../theme.dart';
import '../utils/photo.dart';
import '../utils/heavy.dart';
import 'jd_widgets.dart';

/// 프로필 사진으로 쓸 사진 한 장을 고른다. 고르지 않으면 null. 테스트에서 바꿔 끼운다.
Future<Uint8List?> Function() pickProfilePhoto = () async {
  final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 800, maxHeight: 800);
  return f == null ? null : await f.readAsBytes();
};

/// 사진을 골라 작게 줄인다. 고르지 않았거나 읽지 못하면 null (읽지 못했으면 안내를 띄운다).
Future<Uint8List?> _pickSmall(BuildContext context) async {
  final picked = await pickProfilePhoto();
  if (picked == null) return null;
  try {
    return await runHeavy(prepareProfilePhoto, picked);
  } on PhotoException catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    return null;
  }
}

Future<void> _save(BuildContext context, Future<void> Function() action, String done) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    messenger.showSnackBar(SnackBar(content: Text(done)));
  } catch (_) {
    messenger.showSnackBar(const SnackBar(content: Text('사진을 저장하지 못했어요. 잠시 후 다시 시도해 주세요.')));
  }
}

/// 마이 탭: 기본 프로필 사진. 방에서 따로 고르지 않으면 모든 방에서 이 사진이 보인다.
class ProfilePhotoCard extends StatefulWidget {
  const ProfilePhotoCard({super.key, required this.photos});

  final ProfilePhotos photos;

  @override
  State<ProfilePhotoCard> createState() => _ProfilePhotoCardState();
}

class _ProfilePhotoCardState extends State<ProfilePhotoCard> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.photos.ensureMine();
  }

  Future<void> _run(Future<Uint8List?> Function() pick, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final jpeg = await pick();
      if (!mounted) return;
      await _save(context, () => widget.photos.setMine(jpeg), done);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change() async {
    if (_busy) return;
    final jpeg = await _pickSmall(context);
    if (jpeg == null || !mounted) return;
    await _run(() async => jpeg, '프로필 사진을 바꿨어요.');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.photos,
      builder: (context, _) {
        final url = widget.photos.myUrl;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Semantics(
                  label: url == null ? '프로필 사진 없음' : '내 프로필 사진',
                  child: ExcludeSemantics(child: FriendAvatar(name: '나', index: 0, size: 64, photoUrl: url)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('프로필 사진', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: JdColors.ink)),
                      const SizedBox(height: 4),
                      Text('모든 챌린지방에 보이는 기본 사진이에요.\n방마다 다르게 하려면 방 참가자 목록에서 내 사진을 눌러요.',
                          style: TextStyle(fontSize: 12, color: JdColors.subtle)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: _busy ? null : _change,
                            child: Text(url == null ? '사진 고르기' : '사진 바꾸기'),
                          ),
                          if (url != null)
                            TextButton(
                              onPressed: _busy ? null : () => _run(() async => null, '프로필 사진을 지웠어요.'),
                              child: const Text('지우기'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 방 화면: 이 방에서만 쓸 프로필 사진 고르기, 또는 기본 사진으로 돌아가기.
Future<void> showRoomPhotoSheet(BuildContext context, {required String roomId, required String nickname}) {
  final photos = ProfilePhotos.instance;
  if (photos == null) return Future.value();
  photos.ensureMine();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: JdColors.paper,
    showDragHandle: true,
    builder: (sheet) => ListenableBuilder(
      listenable: photos,
      builder: (sheet, _) {
        final mine = photos.mineIn(roomId);
        final roomOnly = mine?.roomOnly ?? false;
        Future<void> apply(Uint8List? jpeg, String done) async {
          Navigator.of(sheet).pop();
          await _save(context, () => photos.setRoom(roomId, jpeg), done);
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('이 방 프로필 사진', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: JdColors.ink)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    FriendAvatar(name: nickname, index: 0, size: 64, photoUrl: mine?.url),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        roomOnly
                            ? '이 방에서만 쓰는 사진이에요. 다른 방에는 기본 프로필 사진이 보여요.'
                            : photos.myUrl != null
                                ? '지금은 기본 프로필 사진이 보여요. 이 방에서만 다른 사진을 쓸 수 있어요.'
                                : '아직 사진이 없어서 닉네임 첫 글자가 보여요.',
                        style: TextStyle(fontSize: 13, color: JdColors.subtle),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    final jpeg = await _pickSmall(context);
                    if (jpeg != null && sheet.mounted) await apply(jpeg, '이 방 프로필 사진을 바꿨어요.');
                  },
                  child: Text(roomOnly ? '이 방 사진 다른 걸로 바꾸기' : '이 방에서만 쓸 사진 고르기'),
                ),
                if (roomOnly) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => apply(null, '기본 프로필 사진으로 바꿨어요.'),
                    child: const Text('기본 프로필 사진 쓰기'),
                  ),
                ],
                const SizedBox(height: 8),
                Text('기본 프로필 사진은 내 정보 탭에서 바꿀 수 있어요.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: JdColors.faint)),
              ],
            ),
          ),
        );
      },
    ),
  );
}
