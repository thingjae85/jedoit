import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/mission.dart';
import '../models/mission_record.dart';
import '../services/location.dart';
import '../services/mission_store.dart';
import '../services/record_repository.dart';
import '../services/space_store.dart';
import '../theme.dart';
import '../utils/before_after.dart';
import '../utils/format.dart';
import '../utils/photo.dart';
import '../utils/walk_meter.dart';
import '../widgets/mission_parts.dart';
import '../widgets/pixel_ui.dart';
import '../widgets/stored_photo.dart';
import '../utils/heavy.dart';

/// 사진 한 장을 고른다. 고르지 않으면 null. 테스트에서 바꿔 끼운다.
typedef PhotoPicker = Future<Uint8List?> Function();

Future<Uint8List?> pickPhotoFromDevice() async {
  final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1080, maxHeight: 1080);
  return f == null ? null : await f.readAsBytes();
}

Future<Uint8List?> takePhotoWithCamera() async {
  final f = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1080, maxHeight: 1080);
  return f == null ? null : await f.readAsBytes();
}

/// 혼자 하는 미션 화면. 미션을 증명하는 곳이 아니라 해낸 일을 남기는 곳이다.
/// 미션의 수행 방식([ProofType])에 따라 타이머·사진·전후 비교·산책·글·편지 화면을 보여 준다.
/// 저장하면 보상 결과를 보여 주고, 닫을 때 저장한 기록을 돌려준다.
class MissionScreen extends StatefulWidget {
  const MissionScreen({
    super.key,
    required this.mission,
    required this.repository,
    this.theme,
    this.dayColor,
    this.level,
    this.records = const [],
    this.store,
    this.space,
    this.pickPhoto = pickPhotoFromDevice,
    this.takePhoto = takePhotoWithCamera,
    this.watchPosition = watchDevicePosition,
    this.onRerollTheme,
    this.onLevelChanged,
    this.clock = DateTime.now,
  });

  final Mission mission;
  final RecordRepository repository;

  /// 오늘의 발견 주제.
  final DiscoveryTheme? theme;

  /// 오늘의 색깔.
  final DayColor? dayColor;

  /// 처음 골라 둘 난이도. 없으면 기본 목표.
  final int? level;

  /// 지금까지의 기록. 중복 보상 확인, 지난 기록 보기에 쓴다.
  final List<MissionRecord> records;

  /// 타이머·산책 진행 상태 저장소. 없으면 기기 저장소.
  final MissionStore? store;

  /// 편지 저장소. 없으면 기기 저장소.
  final SpaceStore? space;

  final PhotoPicker pickPhoto;
  final PhotoPicker takePhoto;
  final PositionWatcher watchPosition;

  /// 오늘의 발견 주제를 한 번 바꾼다. 바뀐 주제를 돌려준다. null이면 버튼을 숨긴다.
  final Future<DiscoveryTheme?> Function()? onRerollTheme;

  /// 난이도를 바꾸면 오늘의 미션에도 남긴다.
  final ValueChanged<int>? onLevelChanged;

  final DateTime Function() clock;

  @override
  State<MissionScreen> createState() => _MissionScreenState();
}

class _MissionScreenState extends State<MissionScreen> {
  static const int memoMaxLength = 200;
  static const int journalMaxLength = 500;

  late final MissionStore _store = widget.store ?? MissionStore();
  late final SpaceStore _space = widget.space ?? SpaceStore();
  late final DateTime _openedAt = widget.clock();
  late int _level = widget.level ?? 1;
  late DiscoveryTheme? _theme = widget.theme;

  final _memo = TextEditingController();
  final _song = TextEditingController();
  final _artist = TextEditingController();
  final _three = [TextEditingController(), TextEditingController(), TextEditingController()];
  final _letterTitle = TextEditingController();
  final _manualMinutes = TextEditingController();
  final _manualMeters = TextEditingController();

  String? _photo; // base64 JPEG (전후 비교에서는 '한 뒤')
  String? _before;
  int? _change; // 전후 사진이 얼마나 달라졌는지(%)
  bool _pickingPhoto = false;
  bool _saving = false;
  String? _emotion;
  int _letterDays = FutureLetter.choices.first;
  bool _rerolled = false;

  // 타이머·산책
  MissionSession? _session;
  Timer? _ticker;
  StreamSubscription<GeoFix>? _gps;
  WalkMeter? _meter;
  String? _gpsError;
  bool _manualWalk = false;

  MissionRecord? _saved;
  bool _firstToday = false;

  Mission get m => widget.mission;
  ProofType get proof => m.proof;
  bool get _alreadyRewarded => rewardedOn(widget.records, m.id, _openedAt);

  @override
  void initState() {
    super.initState();
    _firstToday = !widget.records.any((r) => r.counts && sameDay(r.completedAt, _openedAt));
    if (proof == ProofType.timer || proof == ProofType.walk || proof == ProofType.beforeAfter) _restoreSession();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _stopGps();
    for (final c in [_memo, _song, _artist, _letterTitle, _manualMinutes, _manualMeters, ..._three]) {
      c.dispose();
    }
    super.dispose();
  }

  // ───────── 진행 상태 (타이머·산책·전후 사진) ─────────

  Future<void> _restoreSession() async {
    final s = await _store.loadSession(m.id);
    if (!mounted || s == null) return;
    if (s.day != missionDayKey(_openedAt)) {
      // 어제 켜 둔 타이머는 이어 하지 않는다.
      await _store.clearSession(m.id);
      return;
    }
    setState(() {
      _session = s;
      if (s.level != null && m.hasLevels) _level = s.level!;
      _before = s.beforePhoto;
    });
    if (s.running) {
      _startTicker();
      if (proof == ProofType.walk) _startGps(s.meters);
    }
  }

  Future<void> _saveSession(MissionSession s) async {
    setState(() => _session = s);
    try {
      await _store.saveSession(s);
    } catch (_) {}
  }

  MissionSession _newSession(DateTime now) =>
      MissionSession(missionId: m.id, day: missionDayKey(now), startedAt: now, level: m.hasLevels ? _level : null);

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _start() async {
    final now = widget.clock();
    final s = (_session ?? _newSession(now)).resume(now);
    await _saveSession(s);
    _startTicker();
    if (proof == ProofType.walk && !_manualWalk) _startGps(s.meters);
  }

  /// 위치 받기를 멈춘다. 오류로 이미 끝난 구독은 cancel이 끝나지 않을 수 있어 기다리지 않는다.
  void _stopGps() {
    unawaited(_gps?.cancel());
    _gps = null;
  }

  Future<void> _pause() async {
    final s = _session;
    if (s == null) return;
    _ticker?.cancel();
    _stopGps();
    _meter?.resetAnchor();
    await _saveSession(s.pause(widget.clock()).withMeters(_meter?.meters ?? s.meters));
  }

  Future<void> _reset() async {
    _ticker?.cancel();
    _stopGps();
    _meter = null;
    setState(() => _session = null);
    await _store.clearSession(m.id);
    if (_before != null) await _saveSession(_newSession(widget.clock()).withBefore(_before));
  }

  void _startGps(double startMeters) {
    _stopGps();
    _meter = WalkMeter(meters: startMeters);
    setState(() => _gpsError = null);
    try {
      _gps = widget.watchPosition().listen(
        (fix) {
          final meter = _meter;
          final s = _session;
          if (meter == null || s == null || !mounted) return;
          final added = meter.add(fix, widget.clock());
          if (added > 0) {
            _saveSession(s.withMeters(meter.meters));
          } else {
            setState(() {});
          }
        },
        onError: (Object e) {
          _gps = null;
          if (!mounted) return;
          setState(() => _gpsError = e is LocationException ? e.message : '위치를 읽지 못했어요.');
        },
        cancelOnError: true,
      );
    } catch (e) {
      _gpsError = e is LocationException ? e.message : '위치를 읽지 못했어요.';
    }
  }

  Duration get _elapsed => _session?.elapsed(widget.clock()) ?? Duration.zero;
  Duration get _target => Duration(minutes: m.minutesAt(_level));
  double get _meters => _meter?.meters ?? _session?.meters ?? 0;

  void _setLevel(int level) {
    setState(() => _level = level);
    widget.onLevelChanged?.call(level);
    final s = _session;
    if (s != null) _saveSession(s.withLevel(level));
  }

  // ───────── 사진 ─────────

  Future<String?> _pick(PhotoPicker picker) async {
    if (_pickingPhoto) return null;
    setState(() => _pickingPhoto = true);
    try {
      final bytes = await picker();
      if (bytes == null || !mounted) return null;
      return await runHeavy(makeKeepsakePhoto, bytes);
    } on PhotoException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('사진을 불러오지 못했어요')));
      }
    } finally {
      if (mounted) setState(() => _pickingPhoto = false);
    }
    return null;
  }

  Future<void> _addPhoto(PhotoPicker picker) async {
    final p = await _pick(picker);
    if (p != null && mounted) {
      setState(() => _photo = p);
      _compare();
    }
  }

  Future<void> _addBefore(PhotoPicker picker) async {
    final p = await _pick(picker);
    if (p == null || !mounted) return;
    setState(() => _before = p);
    await _saveSession((_session ?? _newSession(widget.clock())).withBefore(p));
    _compare();
  }

  Future<void> _removeBefore() async {
    setState(() {
      _before = null;
      _change = null;
    });
    final s = _session;
    if (s != null) await _saveSession(s.withBefore(null));
  }

  /// 진행 중인 변화량 계산. 저장할 때 끝나기를 기다려 값이 빠지지 않게 한다.
  Future<void>? _comparing;

  void _compare() {
    if (proof != ProofType.beforeAfter || _before == null || _photo == null) {
      _change = null;
      return;
    }
    final before = _before!, photo = _photo!;
    // 사진 두 장을 풀어 비교하는 일은 화면 밖에서 한다.
    _comparing = () async {
      try {
        final change = await runHeavy(changePercentOf, (base64Decode(before), base64Decode(photo)));
        if (mounted && _before == before && _photo == photo) setState(() => _change = change);
      } catch (_) {}
    }();
  }

  Future<void> _reroll() async {
    final next = await widget.onRerollTheme?.call();
    if (next != null && mounted) {
      setState(() {
        _theme = next;
        _rerolled = true;
      });
    }
  }

  // ───────── 완료 ─────────

  /// 남길 내용이 곧 미션인 경우 그 내용이 있는지. 없으면 안내 문구를 돌려준다.
  String? get _missing {
    switch (proof) {
      case ProofType.photo:
        return _photo == null && _memo.text.trim().isEmpty ? '사진을 찍거나 한 줄을 남겨 주세요' : null;
      case ProofType.journal:
        return switch (m.journal) {
          JournalStyle.emotion => _emotion == null && _memo.text.trim().isEmpty ? '기분을 고르거나 한 줄을 적어 주세요' : null,
          JournalStyle.song => _song.text.trim().isEmpty ? '노래 제목을 적어 주세요' : null,
          JournalStyle.three => _three.every((c) => c.text.trim().isEmpty) ? '하나라도 적어 주세요' : null,
          _ => _memo.text.trim().isEmpty ? '한 줄을 적어 주세요' : null,
        };
      case ProofType.letter:
        return _memo.text.trim().isEmpty ? '편지 내용을 적어 주세요' : null;
      case ProofType.walk:
        if (_manualWalk) {
          final mins = int.tryParse(_manualMinutes.text.trim());
          return mins == null || mins <= 0 ? '걸은 시간을 적어 주세요' : null;
        }
        return null;
      default:
        return null;
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final missing = _missing;
    if (missing != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(missing)));
      return;
    }
    setState(() => _saving = true);
    await _comparing;
    final now = widget.clock();
    final data = <String, dynamic>{};
    var memo = _memo.text.trim();
    String? theme = _theme?.id;

    switch (proof) {
      case ProofType.timer:
        final secs = _elapsed.inSeconds;
        if (secs > 0) data['seconds'] = secs;
        data['targetMinutes'] = m.minutesAt(_level);
        data['goalMet'] = _elapsed >= _target;
      case ProofType.walk:
        if (_manualWalk) {
          final mins = int.tryParse(_manualMinutes.text.trim()) ?? 0;
          final meters = int.tryParse(_manualMeters.text.trim());
          data['seconds'] = mins.clamp(0, 600) * 60;
          if (meters != null && meters > 0) data['meters'] = meters.clamp(0, 100000);
          data['manual'] = true;
        } else {
          final secs = _elapsed.inSeconds;
          if (secs > 0) data['seconds'] = secs;
          if (_meters >= 1) data['meters'] = _meters.round();
        }
        data['targetMinutes'] = m.minutesAt(_level);
        data['goalMet'] = Duration(seconds: (data['seconds'] as int?) ?? 0) >= _target;
      case ProofType.journal:
        if (_emotion != null) data['emotion'] = _emotion;
        if (m.journal == JournalStyle.song) {
          data['song'] = _song.text.trim();
          if (_artist.text.trim().isNotEmpty) data['artist'] = _artist.text.trim();
        }
        if (m.journal == JournalStyle.three) {
          final items = [for (final c in _three) if (c.text.trim().isNotEmpty) c.text.trim()];
          data['items'] = items;
          memo = [items.join(', '), if (memo.isNotEmpty) memo].join('\n');
        }
        if (m.journal == JournalStyle.memory) {
          final past = _memoryRecord;
          if (past != null) data['memoryOf'] = past.id;
        }
      case ProofType.beforeAfter:
        if (_change != null) data['change'] = _change;
      default:
        break;
    }
    if (m.id == 'today_color') theme = widget.dayColor?.id;

    FutureLetter? letter;
    if (proof == ProofType.letter) {
      letter = FutureLetter(
        id: 'letter-${now.microsecondsSinceEpoch}',
        title: _letterTitle.text.trim(),
        text: memo,
        writtenAt: now,
        arrivesAt: DateTime(now.year, now.month, now.day + _letterDays, now.hour, now.minute),
      );
      data['letterId'] = letter.id;
      data['days'] = _letterDays;
      data['arrivesAt'] = letter.arrivesAt.toIso8601String();
      // 편지 내용은 편지함에만 두고, 기록(과 서버 백업)에는 남기지 않는다.
      memo = letter.title;
    }

    final reward = _alreadyRewarded ? 0 : m.rewardAt(_level);
    final record = MissionRecord(
      id: '${m.id}-${now.microsecondsSinceEpoch}',
      missionId: m.id,
      startedAt: _session?.startedAt ?? _openedAt,
      completedAt: now,
      memo: memo,
      title: m.isCustom ? m.title : null,
      theme: theme,
      photo: _photo,
      beforePhoto: proof == ProofType.beforeAfter ? _before : null,
      category: m.category.name,
      proof: proof.name,
      level: m.hasLevels ? _level : null,
      reward: reward,
      data: data,
    );

    try {
      if (letter != null) {
        final prefs = await _space.load();
        await _space.saveLetters([...prefs.letters, letter]);
      }
      await widget.repository.add(record);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('저장하지 못했어요. 잠시 후 다시 시도해 주세요')),
      );
      return;
    }
    _ticker?.cancel();
    _stopGps();
    try {
      await _store.clearSession(m.id);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _saving = false;
      _saved = record;
    });
  }

  void _close() => Navigator.of(context).pop(_saved);

  // ───────── 화면 ─────────

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    return PopScope(
      canPop: saved == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && saved != null) _close();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
        body: saved != null
            ? MissionResultView(mission: m, record: saved, firstToday: _firstToday && saved.counts, onDone: _close)
            : _form(context),
      ),
    );
  }

  Widget _form(BuildContext context) {
    final running = _session?.running ?? false;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _header(),
        if (m.hasLevels) ...[
          const SizedBox(height: 14),
          Text('오늘의 목표', style: gameText(size: 14)),
          const SizedBox(height: 6),
          LevelPicker(mission: m, level: _level, onChanged: _saving ? null : _setLevel),
          const SizedBox(height: 4),
          Text('작은 시작만 해도 똑같이 완료예요.', style: TextStyle(fontSize: 12, color: JdColors.faint)),
        ],
        const SizedBox(height: 18),
        ...switch (proof) {
          ProofType.timer => _timerBody(running),
          ProofType.walk => _walkBody(running),
          ProofType.photo => _photoBody(),
          ProofType.beforeAfter => _beforeAfterBody(),
          ProofType.journal => _journalBody(),
          ProofType.letter => _letterBody(),
          ProofType.quick => _quickBody(),
        },
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('missionDone'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '저장 중...' : _doneLabel),
        ),
        const SizedBox(height: 8),
        Text(
          _alreadyRewarded
              ? '오늘 이미 보상을 받은 미션이라 기록만 남아요.'
              : switch (proof) {
                  ProofType.photo => '사진은 해낸 걸 검사하는 게 아니라 오늘의 기록으로 남아요.',
                  ProofType.journal => '나만 보는 기록이에요. 날짜별로 다시 볼 수 있어요.',
                  ProofType.letter => '편지를 쓰면 바로 완료예요. 여는 건 도착한 날에.',
                  _ => '기록 없이도 완료할 수 있어요.',
                },
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: JdColors.faint),
        ),
      ],
    );
  }

  String get _doneLabel => switch (proof) {
        ProofType.letter => '봉인하고 보내기',
        ProofType.timer || ProofType.walk => (_session != null ? '끝내기' : '미션 완료'),
        _ => '미션 완료',
      };

  Widget _header() {
    final dayColor = widget.dayColor;
    final theme = _theme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MissionIcon(mission: m, size: 56),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CategoryBadge(category: m.category, special: m.special),
              const SizedBox(height: 6),
              if (m.id == 'discovery' && theme != null) ...[
                Text('오늘의 주제: ${theme.title}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(theme.hint, style: TextStyle(fontSize: 14, color: JdColors.subtle)),
              ] else if (m.id == 'today_color' && dayColor != null) ...[
                Row(
                  children: [
                    Container(
                      key: const Key('dayColorSwatch'),
                      width: 22,
                      height: 22,
                      decoration: ShapeDecoration(
                        color: dayColor.color,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: JdColors.edgeStrong, width: 1.5)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text('오늘의 색: ${dayColor.name}',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text('예) ${dayColor.hint}', style: TextStyle(fontSize: 14, color: JdColors.subtle)),
              ] else
                Text(m.description, style: TextStyle(fontSize: 15, color: JdColors.subtle)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(missionMetaLine(m, _level), style: TextStyle(fontSize: 12, color: JdColors.faint)),
                  RewardTag(coins: _alreadyRewarded ? 0 : m.rewardAt(_level), muted: _alreadyRewarded),
                ],
              ),
              if (m.id == 'discovery' && widget.onRerollTheme != null && !_rerolled)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TinyButton(label: '다른 주제', icon: Icons.shuffle_rounded, onTap: _reroll),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _memoField({String? label, String? hint, int maxLength = memoMaxLength, int maxLines = 3, Key? key}) =>
      TextField(
        key: key,
        controller: _memo,
        enabled: !_saving,
        maxLength: maxLength,
        maxLines: maxLines,
        minLines: 1,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: label ?? '메모 (선택)', hintText: hint ?? '어땠는지 한 줄 남겨 보세요'),
      );

  List<Widget> _optionalPhoto({String title = '오늘의 순간 남기기 (선택)'}) => [
        Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('사진과 메모는 나만 봐요. 사진은 방 벽 액자에 걸려요.', style: TextStyle(fontSize: 12, color: JdColors.subtle)),
        const SizedBox(height: 12),
        if (_photo == null)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _saving || _pickingPhoto ? null : () => _addPhoto(widget.takePhoto),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('카메라'),
              ),
              OutlinedButton.icon(
                onPressed: _saving || _pickingPhoto ? null : () => _addPhoto(widget.pickPhoto),
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(_pickingPhoto ? '사진 불러오는 중...' : '앨범'),
              ),
            ],
          )
        else
          Row(
            children: [
              ClipPath(
                clipper: const ShapeBorderClipper(shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                child: StoredPhoto(_photo!, width: 88, height: 88, fit: BoxFit.cover),
              ),
              const SizedBox(width: 12),
              TextButton(
                onPressed: _saving ? null : () => setState(() => _photo = null),
                child: const Text('사진 빼기'),
              ),
            ],
          ),
        const SizedBox(height: 12),
      ];

  List<Widget> _quickBody() => [
        ..._optionalPhoto(),
        _memoField(),
      ];

  List<Widget> _timerBody(bool running) {
    final elapsed = _elapsed;
    final target = _target;
    final reached = elapsed >= target;
    final started = _session != null && (_session!.running || _session!.accumulated > Duration.zero);
    return [
      Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
        decoration: ShapeDecoration(color: JdColors.cream, shape: JdShapes.card),
        child: Column(
          children: [
            Text(
              formatDuration(elapsed),
              key: const Key('timerText'),
              style: TextStyle(
                  fontSize: 52,
                  fontWeight: FontWeight.w800,
                  color: JdColors.soloText,
                  fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Text('목표 ${formatDuration(target)}', style: TextStyle(fontSize: 13, color: JdColors.subtle)),
            const SizedBox(height: 10),
            SoftBar(
              value: target.inSeconds == 0 ? 1 : math.min(1, elapsed.inSeconds / target.inSeconds),
              color: JdColors.leaf,
              height: 12,
            ),
            const SizedBox(height: 10),
            Text(
              reached
                  ? '목표 시간을 채웠어요. 더 해도 되고, 끝내도 돼요.'
                  : started
                      ? '다른 화면에 다녀와도 시간은 계속 흘러요. 먼저 끝내도 완료예요.'
                      : m.id == 'do_nothing'
                          ? '시작을 누르고 휴대폰을 내려놓아요.'
                          : '시작을 누르면 시간을 재요. 타이머 없이 완료해도 돼요.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: JdColors.soloText),
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!running)
                  FilledButton.tonalIcon(
                    key: const Key('timerStart'),
                    onPressed: _saving ? null : _start,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(started ? '이어하기' : '시작'),
                  )
                else
                  FilledButton.tonalIcon(
                    key: const Key('timerPause'),
                    onPressed: _saving ? null : _pause,
                    icon: const Icon(Icons.pause_rounded),
                    label: const Text('일시 정지'),
                  ),
                if (started)
                  TextButton(onPressed: _saving ? null : _reset, child: const Text('처음부터')),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      _memoField(
        label: m.prompt == null ? '감상 (선택)' : '${m.prompt} (선택)',
        hint: m.id == 'do_nothing' ? '쉬고 나니 어떤지' : '해 보니 어땠는지',
      ),
    ];
  }

  List<Widget> _walkBody(bool running) {
    final elapsed = _elapsed;
    final target = _target;
    final started = _session != null && (_session!.running || _session!.accumulated > Duration.zero);
    final meter = _meter;
    final waiting = running && meter != null && !meter.hasFix && _gpsError == null;
    return [
      if (_manualWalk) ...[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: ShapeDecoration(color: JdColors.cream, shape: JdShapes.card),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('직접 적기', style: gameText(size: 14)),
              const SizedBox(height: 4),
              Text('위치를 못 써도 괜찮아요. 걸은 만큼 적어 주세요.', style: TextStyle(fontSize: 12, color: JdColors.subtle)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('manualMinutes'),
                      controller: _manualMinutes,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: '걸은 시간', suffixText: '분'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _manualMeters,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '거리 (선택)', suffixText: 'm'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => setState(() => _manualWalk = false),
                  child: const Text('위치로 재기'),
                ),
              ),
            ],
          ),
        ),
      ] else
        Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          decoration: ShapeDecoration(color: JdColors.cream, shape: JdShapes.card),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: _BigStat(label: '걸은 시간', value: formatDuration(elapsed), valueKey: const Key('timerText'))),
                  Expanded(child: _BigStat(label: '거리', value: distanceLabel(_meters.round()), valueKey: const Key('walkMeters'))),
                ],
              ),
              const SizedBox(height: 10),
              SoftBar(
                value: target.inSeconds == 0 ? 1 : math.min(1, elapsed.inSeconds / target.inSeconds),
                color: JdColors.leaf,
                height: 12,
              ),
              const SizedBox(height: 8),
              Text(
                _gpsError != null
                    ? '$_gpsError 시간만 재거나 직접 적을 수 있어요.'
                    : elapsed >= target
                        ? '목표 ${m.goalAt(_level)?.label ?? ''} 달성! 더 걸어도 좋아요.'
                        : waiting
                            ? '위치를 찾는 중이에요. 밖에서 더 정확해요.'
                            : (meter?.rejected ?? 0) > 3
                                ? '위치 신호가 약해 일부 거리는 빼고 셌어요.'
                                : '화면을 켜 두면 거리가 더 정확해요. 이동 경로는 저장하지 않아요.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: _gpsError != null ? JdColors.woodText : JdColors.soloText),
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!running)
                    FilledButton.tonalIcon(
                      key: const Key('timerStart'),
                      onPressed: _saving ? null : _start,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(started ? '이어 걷기' : '산책 시작'),
                    )
                  else
                    FilledButton.tonalIcon(
                      key: const Key('timerPause'),
                      onPressed: _saving ? null : _pause,
                      icon: const Icon(Icons.pause_rounded),
                      label: const Text('잠깐 멈춤'),
                    ),
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () async {
                            if (running) await _pause();
                            setState(() => _manualWalk = true);
                          },
                    child: const Text('직접 적기'),
                  ),
                ],
              ),
            ],
          ),
        ),
      const SizedBox(height: 18),
      ..._optionalPhoto(title: m.id == 'new_route' ? '처음 본 풍경 (선택)' : '오늘의 순간 남기기 (선택)'),
      _memoField(hint: m.id == 'new_route' ? '어떤 길이었는지' : '걸으며 본 것, 느낀 것'),
    ];
  }

  List<Widget> _photoBody() {
    final optionalText = m.id == 'small_happiness' || m.id == 'moment';
    return [
      PhotoSlot(
        key: const Key('photoSlot'),
        photo: _photo,
        busy: _pickingPhoto,
        onCamera: _saving ? null : () => _addPhoto(widget.takePhoto),
        onAlbum: _saving ? null : () => _addPhoto(widget.pickPhoto),
        onRemove: _saving ? null : () => setState(() => _photo = null),
      ),
      const SizedBox(height: 6),
      Text(
        optionalText ? '사진이 없으면 글로만 남겨도 돼요.' : '찍기 어려우면 한 줄로 남겨도 돼요.',
        style: TextStyle(fontSize: 12, color: JdColors.faint),
      ),
      const SizedBox(height: 12),
      _memoField(
        label: '설명',
        hint: switch (m.id) {
          'small_happiness' => '어떤 순간이 행복했나요',
          'today_color' => '어디서 찾았나요',
          'new_place' => '어디에 갔나요',
          'cook' => '무엇을 만들었나요',
          _ => '한 줄 남겨 보세요',
        },
        maxLength: optionalText ? 300 : memoMaxLength,
      ),
    ];
  }

  List<Widget> _beforeAfterBody() {
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: PhotoSlot(
              key: const Key('beforeSlot'),
              label: '하기 전',
              photo: _before,
              compact: true,
              aspect: alignAspect,
              busy: _pickingPhoto && _before == null,
              onCamera: _saving ? null : () => _addBefore(widget.takePhoto),
              onAlbum: _saving ? null : () => _addBefore(widget.pickPhoto),
              onRemove: _saving ? null : _removeBefore,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: PhotoSlot(
              key: const Key('afterSlot'),
              label: '한 뒤',
              photo: _photo,
              compact: true,
              aspect: alignAspect,
              onCamera: _saving ? null : () => _addPhoto(widget.takePhoto),
              onAlbum: _saving ? null : () => _addPhoto(widget.pickPhoto),
              onRemove: _saving ? null : () => setState(() {
                _photo = null;
                _change = null;
              }),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        _change != null
            ? (_change! < minChangePct ? '두 사진이 거의 같아 보여요. 그래도 괜찮아요.' : '사진의 $_change%가 달라졌어요.')
            : _before == null
                ? '시작 전에 한 장 찍어 두면, 끝나고 나란히 비교해 볼 수 있어요. 안 찍어도 완료돼요.'
                : '전 사진은 저장해 뒀어요. 정리하고 와서 한 뒤를 찍어요.',
        style: TextStyle(fontSize: 12, color: JdColors.subtle),
      ),
      const SizedBox(height: 14),
      _memoField(label: '달라진 점 (선택)', hint: '무엇이 달라졌나요'),
    ];
  }

  MissionRecord? get _memoryRecord {
    final cutoff = _openedAt.subtract(const Duration(days: 3));
    final pool = [
      for (final r in widget.records)
        if (r.completedAt.isBefore(cutoff) && (r.memo.isNotEmpty || r.hasPhoto) && r.missionId != 'letter') r
    ];
    if (pool.isEmpty) return null;
    return pool[dayNumber(_openedAt).abs() % pool.length];
  }

  List<Widget> _journalBody() {
    final previous = [for (final r in widget.records) if (r.missionId == m.id) r].take(3).toList();
    return [
      if (m.journal == JournalStyle.memory) _memoryCard(),
      if (m.journal == JournalStyle.emotion) ...[
        Text('지금 기분', style: gameText(size: 14)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (id, emoji) in kEmotions)
              Semantics(
                button: true,
                selected: _emotion == id,
                label: kEmotionNames[id],
                child: InkWell(
                  key: ValueKey('emotion-$id'),
                  customBorder: JdShapes.chip,
                  onTap: _saving ? null : () => setState(() => _emotion = _emotion == id ? null : id),
                  child: Container(
                    width: 64,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: ShapeDecoration(
                      color: _emotion == id ? JdColors.soloTint : JdColors.cream,
                      shape: _emotion == id ? JdShapes.chipOn : JdShapes.chip,
                    ),
                    child: Column(
                      children: [
                        Text(emoji, style: const TextStyle(fontSize: 22)),
                        Text(kEmotionNames[id]!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10, color: JdColors.subtle)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
      ],
      if (m.journal == JournalStyle.song) ...[
        TextField(
          key: const Key('songTitle'),
          controller: _song,
          enabled: !_saving,
          maxLength: 60,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(labelText: '노래 제목'),
        ),
        TextField(
          controller: _artist,
          enabled: !_saving,
          maxLength: 40,
          decoration: const InputDecoration(labelText: '가수 (선택)'),
        ),
      ],
      if (m.journal == JournalStyle.three) ...[
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              key: ValueKey('three-$i'),
              controller: _three[i],
              enabled: !_saving,
              maxLength: 30,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: '${m.prompt ?? '하나'} ${i + 1}', counterText: ''),
            ),
          ),
      ],
      _memoField(
        key: const Key('journalText'),
        label: m.journal == JournalStyle.song || m.journal == JournalStyle.three || m.journal == JournalStyle.emotion
            ? '${m.prompt ?? '한 줄'} (선택)'
            : (m.prompt ?? '한 줄'),
        hint: '편하게 적어요. 나만 봐요.',
        maxLength: journalMaxLength,
        maxLines: 6,
      ),
      if (previous.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('지난 기록', style: gameText(size: 14)),
        const SizedBox(height: 6),
        for (final r in previous) _PastLine(record: r),
      ],
    ];
  }

  Widget _memoryCard() {
    final past = _memoryRecord;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: ShapeDecoration(color: JdColors.cream, shape: JdShapes.card),
      child: past == null
          ? Text('아직 꺼내 볼 지난 기록이 없어요. 기억나는 지난 일을 하나 떠올려 적어 봐요.',
              style: TextStyle(fontSize: 13, color: JdColors.subtle))
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (past.hasPhoto) ...[
                  ClipPath(
                    clipper: const ShapeBorderClipper(shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10)))),
                    child: StoredPhoto(past.photo!, width: 72, height: 72, fit: BoxFit.cover),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${formatDateTime(past.completedAt.toLocal()).substring(0, 10)}의 나',
                          style: TextStyle(fontSize: 12, color: JdColors.faint)),
                      Text(recordTitle(past), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                      if (past.memo.isNotEmpty)
                        Text(past.memo, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  List<Widget> _letterBody() {
    final now = _openedAt;
    final arrive = DateTime(now.year, now.month, now.day + _letterDays);
    return [
      TextField(
        key: const Key('letterTitle'),
        controller: _letterTitle,
        enabled: !_saving,
        maxLength: 30,
        decoration: const InputDecoration(labelText: '제목 (선택)', hintText: '예) 시험 끝난 나에게'),
      ),
      _memoField(
        key: const Key('letterText'),
        label: '편지',
        hint: '미래의 나에게 하고 싶은 말',
        maxLength: 1000,
        maxLines: 8,
      ),
      const SizedBox(height: 6),
      Text('언제 받을까요?', style: gameText(size: 14)),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          for (final d in FutureLetter.choices)
            ChoiceChip(
              key: ValueKey('letterDays-$d'),
              label: Text('$d일 뒤'),
              selected: _letterDays == d,
              onSelected: _saving ? null : (_) => setState(() => _letterDays = d),
            ),
        ],
      ),
      const SizedBox(height: 6),
      Text('${arrive.year}년 ${arrive.month}월 ${arrive.day}일에 편지함과 방 우편함으로 도착해요. 그때까지는 봉인돼서 열어 볼 수 없어요.',
          style: TextStyle(fontSize: 12, color: JdColors.subtle)),
    ];
  }
}

class _BigStat extends StatelessWidget {
  const _BigStat({required this.label, required this.value, this.valueKey});
  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: JdColors.subtle)),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value,
              key: valueKey,
              style: TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w800,
                  color: JdColors.soloText,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ],
    );
  }
}

class _PastLine extends StatelessWidget {
  const _PastLine({required this.record});
  final MissionRecord record;

  @override
  Widget build(BuildContext context) {
    final t = record.completedAt.toLocal();
    final emoji = emotionEmoji(record.emotion);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            child: Text('${t.month}/${t.day}', style: TextStyle(fontSize: 12, color: JdColors.faint)),
          ),
          if (emoji != null) ...[Text(emoji), const SizedBox(width: 6)],
          Expanded(
            child: Text(record.memo.isEmpty ? '-' : record.memo,
                maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }
}

/// 미션 완료 결과: 받은 코인, 오늘 첫 미션 축하, 남은 기록 요약.
class MissionResultView extends StatefulWidget {
  const MissionResultView({
    super.key,
    required this.mission,
    required this.record,
    required this.firstToday,
    required this.onDone,
  });

  final Mission mission;
  final MissionRecord record;
  final bool firstToday;
  final VoidCallback onDone;

  @override
  State<MissionResultView> createState() => _MissionResultViewState();
}

class _MissionResultViewState extends State<MissionResultView> with SingleTickerProviderStateMixin {
  late final AnimationController _pop =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..forward();

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.record;
    final m = widget.mission;
    final facts = recordFacts(r);
    final lines = <String>[
      if (r.counts) '기본 ${m.reward}',
      if (r.counts && m.hasLevels && r.level != null && kLevelBonus[r.level!] > 0)
        '${kLevelNames[r.level!]} +${kLevelBonus[r.level!]}',
      if (r.counts && m.special) '특별 미션 기록 +$kSpecialBonus',
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
      children: [
        Center(
          child: ScaleTransition(
            scale: CurvedAnimation(parent: _pop, curve: Curves.elasticOut),
            child: Column(
              children: [
                MissionIcon(mission: m, size: 72),
                const SizedBox(height: 14),
                if (r.counts)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const PixelCoin(size: 28),
                      const SizedBox(width: 8),
                      Text('+${r.coins}', key: const Key('resultCoins'), style: gameText(size: 32, color: JdColors.woodText)),
                    ],
                  )
                else
                  Text('기록을 남겼어요', style: gameText(size: 22)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (lines.isNotEmpty)
          Text(lines.join(' · '), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: JdColors.subtle)),
        if (!r.counts)
          Text('오늘 이미 보상을 받은 미션이라 코인은 그대로예요.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: JdColors.subtle)),
        const SizedBox(height: 18),
        GamePanel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.firstToday ? '오늘의 첫 미션 완료!' : '${m.title} 완료!',
                style: gameText(size: 16),
              ),
              const SizedBox(height: 4),
              Text(
                widget.firstToday
                    ? '하나만 해도 오늘은 충분해요. 방이 조금 밝아졌어요.'
                    : m.proof == ProofType.letter
                        ? '편지는 봉인해서 보관했어요. 도착하면 방 우편함에서 열어 봐요.'
                        : '오늘의 기록에 남겼어요.',
                style: TextStyle(fontSize: 13, color: JdColors.subtle),
              ),
              if (facts.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in facts)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: ShapeDecoration(color: JdColors.paperDeep, shape: JdShapes.chip),
                        child: Text(f, style: const TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
              ],
              if (r.hasBefore && r.hasPhoto) ...[
                const SizedBox(height: 10),
                BeforeAfterPair(before: r.beforePhoto!, after: r.photo!),
              ] else if (r.hasPhoto) ...[
                const SizedBox(height: 10),
                ClipPath(
                  clipper: const ShapeBorderClipper(shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: StoredPhoto(r.photo!, fit: BoxFit.cover, gaplessPlayback: true),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(key: const Key('resultDone'), onPressed: widget.onDone, child: const Text('방으로 돌아가기')),
      ],
    );
  }
}

/// 전후 사진을 나란히.
class BeforeAfterPair extends StatelessWidget {
  const BeforeAfterPair({super.key, required this.before, required this.after});
  final String before;
  final String after;

  @override
  Widget build(BuildContext context) {
    Widget one(String label, String photo) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: JdColors.subtle, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              ClipPath(
                clipper: const ShapeBorderClipper(shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10)))),
                child: AspectRatio(
                  aspectRatio: alignAspect,
                  child: StoredPhoto(photo, fit: BoxFit.cover, gaplessPlayback: true),
                ),
              ),
            ],
          ),
        );
    return Row(children: [one('전', before), const SizedBox(width: 8), one('후', after)]);
  }
}
