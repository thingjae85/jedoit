import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:video_trim/video_trim.dart';

import '../models/room.dart';
import '../services/location.dart';
import '../services/room_service.dart';
import '../theme.dart';
import '../utils/before_after.dart';
import '../utils/photo.dart';
import '../utils/video.dart';
import '../utils/heavy.dart';
import '../widgets/video_source/video_source.dart';
import 'align_screen.dart';
import 'video_trim_screen.dart';

/// 고른 파일. 동영상은 이름의 확장자로 mp4·mov를 구분한다.
/// [path]는 기기 안 파일 위치로, 아이폰에서 긴 동영상을 자를 때 쓴다.
/// 너무 커서 아직 읽지 않은 동영상은 [bytes]가 비어 있다.
class PickedFile {
  const PickedFile(this.bytes, this.name, {this.path});
  final Uint8List bytes;
  final String name;
  final String? path;
}

typedef FilePicker = Future<PickedFile?> Function();

/// 긴 동영상에서 구간을 골라 자른 MP4 바이트. 그만두면 null.
typedef VideoTrimmer = Future<Uint8List?> Function(PickedFile file);

/// 긴 동영상의 앞 4.8초를 바로 잘라 낸 MP4 바이트.
typedef VideoAutoTrimmer = Future<Uint8List> Function(PickedFile file);

Future<Uint8List> _trimFront(PickedFile file) =>
    trimVideo(file.path!, start: 0, seconds: trimWindowSeconds);

/// 휴대폰 원본 사진(수천 px, 수 MB)을 그대로 받으면 앱 안에서 줄이는 데 몇 초씩 멈춘다.
/// 고를 때 기기(브라우저)가 먼저 긴 변 [maxLongSide]px로 줄여 주게 한다. 위치정보 제거는 그 뒤 [prepareCheckinPhoto]가 한다.
Future<PickedFile?> _pickImage({ImageSource source = ImageSource.gallery}) async {
  final f = await ImagePicker().pickImage(
    source: source,
    maxWidth: maxLongSide.toDouble(),
    maxHeight: maxLongSide.toDouble(),
    imageQuality: 90,
  );
  return f == null ? null : PickedFile(await f.readAsBytes(), f.name);
}

Future<PickedFile?> _pickVideo({ImageSource source = ImageSource.gallery}) async {
  // 카메라로 찍을 때는 5초 미만 규칙에 걸리지 않도록 4.8초에서 녹화를 멈춘다.
  final f = await ImagePicker().pickVideo(
    source: source,
    maxDuration: source == ImageSource.camera ? const Duration(milliseconds: 4800) : const Duration(seconds: 5),
  );
  if (f == null) return null;
  // 아이폰에서는 긴 동영상도 잘라 쓸 수 있으니, 아주 큰 파일은 통째로 읽지 않고 위치만 넘긴다.
  if (canTrimVideo && await f.length() > maxVideoBytes) return PickedFile(Uint8List(0), f.name, path: f.path);
  return PickedFile(await f.readAsBytes(), f.name, path: kIsWeb ? null : f.path);
}

Future<PickedFile?> _takePhoto() => _pickImage(source: ImageSource.camera);
Future<PickedFile?> _recordVideo() => _pickVideo(source: ImageSource.camera);

/// 휴대폰(앱이나 휴대폰 브라우저)에서만 카메라로 바로 찍는 버튼을 보여 준다.
/// 컴퓨터 브라우저는 카메라 대신 파일 고르기가 열리므로 앨범 버튼만 둔다.
bool get _onPhone => defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android;

const _noteMax = 100;

/// 오늘 인증. 방 인증 방식에 따라
/// - 결과: 사진 또는 5초 미만 동영상 + 한 줄
/// - 전후: '전' 사진 + 한 줄을 먼저 올리고, 끝나면 '후' 사진 + 한 줄
/// - 가벼운: "했어요" + 한 줄
class CheckInScreen extends StatefulWidget {
  const CheckInScreen({
    super.key,
    required this.rooms,
    required this.roomId,
    this.mode = CheckinMode.result,
    this.kind = ChallengeKind.tidy,
    this.title = '책상 한 구역 정리',
    this.picker,
    this.videoPicker,
    this.camera,
    this.videoCamera,
    this.showCamera,
    this.captureOnly = false,
    this.trimmer,
    this.autoTrimmer,
    this.locator,
    this.friends = const [],
  });

  final RoomService rooms;
  final String roomId;
  final CheckinMode mode;

  /// 챌린지 종류·이름. 정리 챌린지가 아니면 문구를 이름에 맞춘다.
  final ChallengeKind kind;
  final String title;

  /// 테스트에서 사진·동영상 고르기를 바꿔 끼운다.
  final FilePicker? picker;
  final FilePicker? videoPicker;

  /// 테스트에서 카메라 촬영을 바꿔 끼운다.
  final FilePicker? camera;
  final FilePicker? videoCamera;

  /// 카메라 버튼을 보일지. null이면 휴대폰에서만 보인다.
  final bool? showCamera;

  /// 방 설정 "바로 찍은 것만 받기". 카메라를 쓸 수 있는 휴대폰에서는 앨범 버튼을 숨긴다.
  final bool captureOnly;

  /// 긴 동영상 자르기. 테스트에서 바꿔 끼운다. null이면 아이폰 앱에서만 자르기 화면을 연다.
  final VideoTrimmer? trimmer;

  /// 긴 동영상의 앞부분 자르기. 테스트에서 바꿔 끼운다.
  final VideoAutoTrimmer? autoTrimmer;

  /// 지금 위치 읽기. 테스트에서 바꿔 끼운다.
  final Locator? locator;

  /// 같은 방 친구들. 같이 한 친구를 고르면 친구에게 수락 요청이 간다.
  final List<RoomMember> friends;

  @override
  State<CheckInScreen> createState() => _CheckInScreenState();
}

class _CheckInScreenState extends State<CheckInScreen> {
  final _note = TextEditingController();
  final _beforeNote = TextEditingController();
  Uint8List? _photo;
  CheckinVideo? _video;

  /// 앞부분을 잘라 낸 긴 원본 동영상. "구간 바꾸기"로 다른 부분을 고를 때 쓴다.
  PickedFile? _longVideo;
  Uint8List? _beforePhoto;
  BeforeShot? _savedBefore;
  bool _loadingBefore = false;
  bool _checked = false;
  bool _busy = false;
  String? _error;

  /// 방장이 정한 인증 장소와 내 위치 확인 결과
  RoomPlace? _place;
  PlaceCheck? _placeCheck;
  bool _locating = false;
  String? _placeError;

  /// 전후 인증: 구도를 맞추기 전 '후' 사진과 전후 변화량(%)
  Uint8List? _afterOriginal;
  int? _change;

  /// '전' 사진: 이 화면에서 방금 올린 것 또는 서버에서 내려받은 것
  Uint8List? get _beforeBytes => _beforeImage ?? _savedBefore?.bytes;
  bool get _hasBeforeImage => _beforeBytes != null || (_savedBefore?.url ?? '').isNotEmpty;

  /// 전후 사진이 거의 같으면 인증하지 않는다.
  bool get _tooSimilar => _change != null && _change! < minChangePct;

  /// "같이 했어요"로 고른 친구들
  final _together = <RoomMember>{};

  bool get _placeOk => _place == null || (_placeCheck?.ok ?? false);

  CheckinMode get _mode => widget.mode;
  bool get _tidy => widget.kind == ChallengeKind.tidy;

  /// 전후 인증에서 아직 '전' 사진을 올리지 않았으면 '전' 단계
  bool get _beforeStep => _mode == CheckinMode.beforeAfter && _savedBefore == null;

  @override
  void initState() {
    super.initState();
    if (_mode == CheckinMode.beforeAfter) _loadBefore();
    _loadPlace();
  }

  Future<void> _loadPlace() async {
    try {
      final place = await widget.rooms.place(widget.roomId);
      if (mounted) setState(() => _place = place);
    } catch (_) {
      // 장소를 못 불러오면 서버가 인증할 때 다시 확인한다.
    }
  }

  Future<void> _checkPlace() async {
    setState(() {
      _locating = true;
      _placeError = null;
    });
    try {
      final fix = await (widget.locator ?? currentFix)();
      final check = await widget.rooms.verifyPlace(widget.roomId, lat: fix.lat, lng: fix.lng, accuracy: fix.accuracy);
      if (mounted) setState(() => _placeCheck = check);
    } on LocationException catch (e) {
      if (mounted) setState(() => _placeError = e.message);
    } catch (e) {
      if (mounted) setState(() => _placeError = roomErrorMessage(e));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// '후' 사진을 '전' 사진 구도에 맞추고 변화량을 잰다.
  Future<void> _alignAfter() async {
    final original = _afterOriginal;
    if (original == null) return;
    var photo = original;
    if (_hasBeforeImage) {
      final aligned = await Navigator.of(context).push<Uint8List>(MaterialPageRoute(
        builder: (_) => AlignScreen(after: original, before: _beforeBytes, beforeUrl: _savedBefore?.url),
      ));
      if (!mounted) return;
      if (aligned != null) photo = aligned;
    }
    final before = _beforeBytes;
    // 변화량 계산(사진 두 장 풀기)은 화면 밖에서 하고, 끝나면 사진과 함께 넣는다.
    final change = before == null ? null : await runHeavy(changePercentOf, (before, photo));
    if (!mounted) return;
    setState(() {
      _photo = photo;
      _change = change;
    });
  }

  @override
  void dispose() {
    _note.dispose();
    _beforeNote.dispose();
    super.dispose();
  }

  Future<void> _loadBefore() async {
    setState(() => _loadingBefore = true);
    try {
      final shot = await widget.rooms.beforeToday(widget.roomId);
      if (mounted) setState(() => _savedBefore = shot);
    } catch (_) {
      // 못 불러오면 '전' 단계부터 다시 한다. 다시 올리면 서버가 바꿔 끼운다.
    } finally {
      if (mounted) setState(() => _loadingBefore = false);
    }
  }

  bool get _camera => widget.showCamera ?? _onPhone;
  bool get _album => !(_camera && widget.captureOnly);

  Future<void> _choosePhoto({bool before = false, bool camera = false}) async {
    setState(() => _error = null);
    try {
      final file = await (camera ? (widget.camera ?? _takePhoto) : (widget.picker ?? _pickImage))();
      if (file == null) return;
      final prepared = await runHeavy(prepareCheckinPhoto, file.bytes);
      if (!mounted) return;
      setState(() {
        if (before) {
          _beforePhoto = prepared;
        } else {
          _photo = prepared;
          _video = null;
        }
      });
      if (!before && _mode == CheckinMode.beforeAfter) {
        _afterOriginal = prepared;
        _change = null;
        await _alignAfter();
      }
    } on PhotoException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '사진을 불러오지 못했어요. 다른 사진을 골라 주세요.');
    }
  }

  Future<void> _chooseVideo({bool camera = false}) async {
    setState(() => _error = null);
    try {
      final file = await (camera ? (widget.videoCamera ?? _recordVideo) : (widget.videoPicker ?? _pickVideo))();
      if (file == null) return;
      final CheckinVideo video;
      final long = _needsTrim(file);
      if (long) {
        // 긴 동영상은 앞 4.8초를 바로 잘라 쓴다. 다른 부분은 "구간 바꾸기"로 고른다.
        setState(() => _busy = true);
        try {
          video = prepareCheckinVideo(await (widget.autoTrimmer ?? _trimFront)(file), 'trim.mp4');
        } finally {
          if (mounted) setState(() => _busy = false);
        }
      } else {
        video = prepareCheckinVideo(file.bytes, file.name);
      }
      if (!mounted) return;
      setState(() {
        _video = video;
        _longVideo = long ? file : null;
        _photo = null;
      });
    } on PhotoException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '동영상을 불러오지 못했어요. 다른 동영상을 골라 주세요.');
    }
  }

  /// 앞부분을 자른 긴 동영상에서 다른 구간을 고른다.
  Future<void> _changeRange() async {
    final file = _longVideo;
    if (file == null) return;
    setState(() => _error = null);
    try {
      final trimmed = await (widget.trimmer ?? _openTrim)(file);
      if (trimmed == null || !mounted) return;
      final video = prepareCheckinVideo(trimmed, 'trim.mp4').withSound(_video?.sound ?? false);
      setState(() => _video = video);
    } on PhotoException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '동영상을 자르지 못했어요. 다른 동영상을 골라 주세요.');
    }
  }

  /// 자르기를 쓸 수 있고, 동영상이 5초 이상이거나 너무 커서 아직 읽지 않았으면 자른다.
  bool get _canTrim => canTrimVideo || widget.trimmer != null || widget.autoTrimmer != null;

  bool _needsTrim(PickedFile file) {
    if (!_canTrim || file.path == null) return false;
    if (file.bytes.isEmpty) return true;
    final seconds = mp4DurationSeconds(file.bytes);
    return seconds != null && seconds >= maxVideoSeconds;
  }

  Future<Uint8List?> _openTrim(PickedFile file) => Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(builder: (_) => VideoTrimScreen(path: file.path!)),
      );

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = roomErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveBefore() => _run(() async {
        await widget.rooms.saveBefore(widget.roomId, _beforePhoto!, _beforeNote.text.trim());
        if (!mounted) return;
        setState(() {
          _savedBefore = BeforeShot(url: '', note: _beforeNote.text.trim());
          _beforeImage = _beforePhoto;
          _beforePhoto = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_tidy ? '전 사진을 올렸어요. 정리를 마치면 후 사진을 올려 주세요' : '전 사진을 올렸어요. 다 하고 나면 후 사진을 올려 주세요')),
        );
      });

  /// 이 화면에서 방금 올린 '전' 사진 (서버 주소 없이 바로 보여 줌)
  Uint8List? _beforeImage;

  Future<void> _submit() => _run(() async {
        await widget.rooms.checkIn(widget.roomId,
            photo: _photo,
            video: _video,
            note: _note.text.trim(),
            changePct: _mode == CheckinMode.beforeAfter ? _change : null);
        var tagged = false;
        if (_together.isNotEmpty) {
          // 태그를 못 남겨도 내 인증은 이미 저장됐다.
          try {
            await widget.rooms.tagTogether(widget.roomId, _together.toList());
            tagged = true;
          } catch (_) {}
        }
        if (mounted && tagged) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('${_together.map((f) => f.displayName).join(', ')}에게 같이 했어요를 보냈어요. 수락하면 친구 인증도 올라가요')));
        }
        if (mounted) Navigator.of(context).pop(true);
      });

  bool get _canSubmit {
    if (_busy || !_placeOk) return false;
    return switch (_mode) {
      CheckinMode.light => _note.text.trim().isNotEmpty,
      CheckinMode.result => _checked && (_photo != null || _video != null),
      CheckinMode.beforeAfter => _checked && _photo != null && _savedBefore != null && !_tooSimilar,
    };
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (_mode) {
      CheckinMode.light => '오늘 했어요',
      CheckinMode.result => _tidy ? '오늘 정리 인증' : '오늘 인증',
      CheckinMode.beforeAfter => _tidy ? (_beforeStep ? '정리 전 사진' : '정리 후 사진') : (_beforeStep ? '시작 전 사진' : '다 한 뒤 사진'),
    };
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _loadingBefore
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                if (_place != null && !_beforeStep) _placeCard(_place!),
                ...switch (_mode) {
                  CheckinMode.light => _light(),
                  CheckinMode.result => _result(),
                  CheckinMode.beforeAfter => _beforeStep ? _before() : _after(),
                },
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
              ],
            ),
    );
  }

  Widget _noteField(TextEditingController c, String label, {String? hint}) => TextField(
        controller: c,
        enabled: !_busy,
        maxLength: _noteMax,
        decoration: InputDecoration(labelText: label, hintText: hint),
        onChanged: (_) => setState(() {}),
      );

  Widget _doneCheck() => CheckboxListTile(
        value: _checked,
        onChanged: _busy ? null : (v) => setState(() => _checked = v ?? false),
        title: Text(_tidy ? '오늘 5분 정리를 실제로 했어요' : '오늘 ${withObject(widget.title)} 실제로 했어요'),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: EdgeInsets.zero,
      );

  Widget _submitButton(String label) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.friends.isNotEmpty) _friendPicker(),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: JdColors.together),
            onPressed: _canSubmit ? _submit : null,
            child: Text(_busy ? '올리는 중...' : label),
          ),
        ],
      );

  /// 같이 한 친구 고르기. 친구가 수락하면 이 인증으로 친구 인증도 올라간다.
  Widget _friendPicker() => Padding(
        key: const Key('friendPicker'),
        padding: const EdgeInsets.only(top: 4, bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.groups_rounded, size: 18, color: JdColors.together),
                const SizedBox(width: 6),
                const Text('같이 했어요 (선택)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 2),
            Text('함께한 친구를 고르면, 친구가 수락할 때 이 인증으로 친구 인증도 올라가요.',
                style: TextStyle(fontSize: 12, color: JdColors.subtle)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in widget.friends)
                  FilterChip(
                    label: Text(f.displayName),
                    selected: _together.contains(f),
                    onSelected: _busy
                        ? null
                        : (on) => setState(() => on ? _together.add(f) : _together.remove(f)),
                  ),
              ],
            ),
          ],
        ),
      );

  static const _shareNotice = '· 이 방의 현재 참가자에게 공유돼요\n'
      '· 서버에 저장돼요 (사진의 위치정보는 지우고 올려요)\n'
      '· 방 화면의 내 인증에서 삭제하거나 인증을 취소할 수 있어요\n'
      '· 테스트가 끝나면 7일 안에 삭제돼요\n'
      '얼굴·주소·문서가 찍히지 않았는지 미리보기에서 확인해 주세요.';

  Widget _notice() => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text(_shareNotice, style: Theme.of(context).textTheme.bodySmall),
        ),
      );

  Widget _photoPreview(Uint8List bytes, {String? label}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            children: [
              Image.memory(bytes, height: 280, width: double.infinity, fit: BoxFit.cover),
              if (label != null) Positioned(left: 10, top: 10, child: _Badge(label)),
            ],
          ),
        ),
      );

  List<Widget> _light() => [
        Text('사진 없이 오늘 한 일을 한 줄로 남겨요. 방 친구들 피드에 바로 보여요.', style: TextStyle(fontSize: 15, color: JdColors.subtle)),
        const SizedBox(height: 16),
        _noteField(_note, '오늘의 한 줄', hint: _tidy ? '예: 책상 왼쪽 서랍 정리 끝!' : '예: 오늘은 조금 더 했어요!'),
        const SizedBox(height: 8),
        _submitButton('했어요'),
      ];

  List<Widget> _result() => [
        Text(
            _canTrim
                ? '다 한 뒤 사진 한 장이나 5초 미만 동영상을 올려 주세요. 긴 동영상은 앞 4.8초만 올리고, 다른 구간으로 바꿀 수 있어요.'
                : '다 한 뒤 사진 한 장이나 5초 미만 동영상을 올려 주세요.',
            style: TextStyle(fontSize: 15, color: JdColors.subtle)),
        const SizedBox(height: 12),
        if (_photo != null) _photoPreview(_photo!),
        if (_video != null)
          _VideoPreview(
            key: ObjectKey(_video!.bytes),
            video: _video!,
            label: '동영상 ${_video!.seconds.toStringAsFixed(1)}초 선택됨',
          ),
        if (_video != null && _longVideo != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text('긴 동영상이라 앞 4.8초만 올려요.', style: TextStyle(fontSize: 13, color: JdColors.subtle)),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : _changeRange,
                  icon: const Icon(Icons.content_cut, size: 18),
                  label: const Text('구간 바꾸기'),
                ),
              ],
            ),
          ),
        if (_video != null) ...[
          SegmentedButton<bool>(
            key: const Key('videoSound'),
            segments: const [
              ButtonSegment(value: false, icon: Icon(Icons.volume_off), label: Text('음소거')),
              ButtonSegment(value: true, icon: Icon(Icons.volume_up), label: Text('소리 포함')),
            ],
            selected: {_video!.sound},
            onSelectionChanged: _busy ? null : (v) => setState(() => _video = _video?.withSound(v.first)),
          ),
          const SizedBox(height: 12),
        ],
        if (_camera) ...[
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => _choosePhoto(camera: true),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('사진 찍기'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _busy ? null : () => _chooseVideo(camera: true),
                  icon: const Icon(Icons.videocam_outlined),
                  label: const Text('영상 찍기'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (!_album) _captureOnlyNote(),
        if (_album)
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _choosePhoto(),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('사진'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _chooseVideo,
                  icon: const Icon(Icons.video_library_outlined),
                  label: Text(_canTrim ? '동영상' : '동영상 (5초 미만)'),
                ),
              ),
            ],
          ),
        const SizedBox(height: 12),
        _noteField(_note, '한 줄 (선택)', hint: '어땠는지 한 줄 남겨 보세요'),
        _notice(),
        _doneCheck(),
        _submitButton('인증 저장'),
      ];

  List<Widget> _before() => [
        Text(
            _tidy
                ? '정리를 시작하기 전에 지금 모습을 찍어 두세요. 끝나면 후 사진을 올려 나란히 보여 줘요.'
                : '시작하기 전에 한 장 찍어 두세요. 다 하면 후 사진을 올려 나란히 보여 줘요.',
            style: TextStyle(fontSize: 15, color: JdColors.subtle)),
        const SizedBox(height: 12),
        if (_beforePhoto != null) _photoPreview(_beforePhoto!, label: '전'),
        _shotButtons(
          pick: () => _choosePhoto(before: true),
          take: () => _choosePhoto(before: true, camera: true),
          pickLabel: _beforePhoto == null ? '전 사진 고르기' : '다른 사진 고르기',
        ),
        const SizedBox(height: 12),
        _noteField(_beforeNote, '전 한 줄 (선택)', hint: '예: 서랍이 터지기 직전'),
        _notice(),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: JdColors.together),
          onPressed: _beforePhoto != null && !_busy ? _saveBefore : null,
          child: Text(_busy ? '올리는 중...' : '전 사진 올리기'),
        ),
      ];

  List<Widget> _after() {
    final before = _savedBefore!;
    return [
      Text(_tidy ? '정리를 마쳤으면 전 사진과 같은 자리에서 다시 찍어 주세요.' : '다 했으면 전 사진과 같은 자리에서 한 장 더 찍어 주세요.',
          style: TextStyle(fontSize: 15, color: JdColors.subtle)),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _halfShot('전', before.note, memory: _beforeBytes, url: before.url)),
          const SizedBox(width: 8),
          Expanded(child: _halfShot('후', _note.text.trim(), memory: _photo)),
        ],
      ),
      if (_change != null) _changeResult(_change!),
      if (_photo != null && _hasBeforeImage)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy ? null : _alignAfter,
            icon: const Icon(Icons.crop_rotate, size: 18),
            label: const Text('구도 다시 맞추기'),
          ),
        ),
      const SizedBox(height: 12),
      _shotButtons(
        pick: () => _choosePhoto(),
        take: () => _choosePhoto(camera: true),
        pickLabel: _photo == null ? '후 사진 고르기' : '다른 사진 고르기',
      ),
      TextButton(
        onPressed: _busy ? null : () => setState(() => _savedBefore = null),
        child: Text('전 사진 다시 올리기', style: TextStyle(color: JdColors.subtle)),
      ),
      _noteField(_note, '후 한 줄 (선택)', hint: '예: 서랍이 닫혀요!'),
      _doneCheck(),
      _submitButton('인증 저장'),
    ];
  }

  /// 전후 변화량 결과. 거의 같으면 다시 찍어 달라고 한다.
  Widget _changeResult(int pct) {
    final low = pct < minChangePct;
    final color = low ? Theme.of(context).colorScheme.error : JdColors.together;
    return Container(
      key: const Key('changeResult'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: ShapeDecoration(
        color: low ? color.withValues(alpha: 0.08) : JdColors.togetherTint,
        shape: JdShapes.soft,
      ),
      child: Row(
        children: [
          Icon(low ? Icons.error_outline : Icons.auto_awesome, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              low ? '전 사진과 거의 같아요. 다 한 뒤의 모습을 찍어 주세요.' : '변화 $pct% · 달라진 게 잘 보여요',
              style: TextStyle(fontWeight: FontWeight.w700, color: low ? color : JdColors.togetherText),
            ),
          ),
        ],
      ),
    );
  }

  /// 장소 인증: 방장이 정한 장소 근처인지 서버에 확인한다.
  Widget _placeCard(RoomPlace place) {
    final check = _placeCheck;
    final ok = check?.ok ?? false;
    final String status;
    if (ok) {
      status = '${place.name} 확인됐어요 (${distanceLabel(check!.distance)}). 30분 안에 인증해 주세요.';
    } else if (check != null) {
      status = '${place.name}에서 ${distanceLabel(check.distance)} 떨어져 있어요. ${place.radius}m 안에서 다시 확인해 주세요.';
    } else {
      status = '이 방은 ${place.name} 근처(${place.radius}m 안)에서만 인증할 수 있어요.';
    }
    return Container(
      key: const Key('placeCard'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        color: ok ? JdColors.togetherTint : JdColors.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: ok ? JdColors.together : JdColors.seamDark, width: 1.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(ok ? Icons.where_to_vote_rounded : Icons.place_rounded, color: JdColors.together),
              const SizedBox(width: 8),
              Expanded(child: Text('장소 인증 · ${place.name}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
            ],
          ),
          const SizedBox(height: 6),
          Text(status, key: const Key('placeStatus'), style: const TextStyle(fontSize: 14)),
          if (_placeError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_placeError!, style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.error)),
            ),
          if (!ok) ...[
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: _locating || _busy ? null : _checkPlace,
              icon: const Icon(Icons.my_location),
              label: Text(_locating ? '위치 찾는 중...' : '내 위치 확인'),
            ),
          ],
          const SizedBox(height: 6),
          Text('위치는 거리 확인에만 쓰고, 친구들에게는 장소 이름만 보여요.',
              style: TextStyle(fontSize: 12, color: JdColors.subtle)),
        ],
      ),
    );
  }

  /// 전후 사진 버튼: 휴대폰이면 "찍기"를 앞에, 앨범 고르기를 옆에 둔다.
  Widget _shotButtons({required VoidCallback pick, required VoidCallback take, required String pickLabel}) {
    final album = OutlinedButton.icon(
      onPressed: _busy ? null : pick,
      icon: const Icon(Icons.photo_library_outlined),
      label: Text(pickLabel),
    );
    if (!_camera) return album;
    if (!_album) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.tonalIcon(
            onPressed: _busy ? null : take,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('사진 찍기'),
          ),
          _captureOnlyNote(),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: _busy ? null : take,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('사진 찍기'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: album),
      ],
    );
  }

  Widget _captureOnlyNote() => Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 4),
        child: Text('이 방은 그 자리에서 바로 찍은 사진·영상만 받아요.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: JdColors.subtle)),
      );

  Widget _halfShot(String label, String? note, {Uint8List? memory, String? url}) {
    final Widget image;
    if (memory != null) {
      image = Image.memory(memory, fit: BoxFit.cover);
    } else if (url != null && url.isNotEmpty) {
      image = Image.network(url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const _Blank());
    } else {
      image = const _Blank();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(
            aspectRatio: 3 / 4,
            child: Stack(fit: StackFit.expand, children: [image, Positioned(left: 8, top: 8, child: _Badge(label))]),
          ),
        ),
        if (note != null && note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(note, style: const TextStyle(fontSize: 13)),
          ),
      ],
    );
  }
}

/// 고른 동영상을 올리기 전에 소리 없이 반복해서 보여 준다. 소리 포함을 고르면 소리도 낸다.
/// 재생 준비 전이나 재생할 수 없을 때는 길이만 적힌 칸을 보여 준다.
class _VideoPreview extends StatefulWidget {
  const _VideoPreview({super.key, required this.video, required this.label});
  final CheckinVideo video;
  final String label;

  @override
  State<_VideoPreview> createState() => _VideoPreviewState();
}

class _VideoPreviewState extends State<_VideoPreview> {
  LocalVideoSource? _source;
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final source = await LocalVideoSource.open(widget.video.bytes, widget.video.ext);
      if (_disposed) {
        source.release();
        return;
      }
      _source = source;
      final c = _controller = source.controller();
      await c.initialize();
      if (_disposed) return;
      await c.setLooping(true);
      await c.setVolume(widget.video.sound ? 1 : 0);
      await c.play();
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      // 재생하지 못하면 길이만 적힌 칸을 그대로 둔다.
    }
  }

  @override
  void didUpdateWidget(_VideoPreview old) {
    super.didUpdateWidget(old);
    if (old.video.sound != widget.video.sound && _ready) {
      _controller?.setVolume(widget.video.sound ? 1 : 0);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _controller?.dispose();
    _source?.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (!_ready || c == null) {
      return Container(
        height: 120,
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: JdColors.togetherTint, borderRadius: BorderRadius.circular(16)),
        alignment: Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.videocam, color: JdColors.together),
            const SizedBox(width: 8),
            Text(widget.label, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      );
    }
    final size = c.value.size;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 280,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: Colors.black,
                child: FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox(
                    width: size.width > 0 ? size.width : 4,
                    height: size.height > 0 ? size.height : 3,
                    child: VideoPlayer(c),
                  ),
                ),
              ),
              Positioned(left: 10, top: 10, child: _Badge(widget.label)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
        child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      );
}

class _Blank extends StatelessWidget {
  const _Blank();

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: JdColors.empty,
        child: Center(child: Icon(Icons.image_outlined, color: JdColors.faint)),
      );
}
