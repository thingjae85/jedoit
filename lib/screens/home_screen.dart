import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config.dart';
import '../models/buddy.dart';
import '../models/decor.dart';
import '../models/mission.dart';
import '../models/mission_record.dart';
import '../models/return_days.dart';
import '../models/room.dart';
import '../models/space.dart';
import '../models/space_art.dart';
import '../services/account_service.dart';
import '../services/draft_store.dart';
import '../services/profile_photos.dart';
import '../services/room_service.dart';
import '../services/record_repository.dart';
import '../services/space_store.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/photo.dart';
import '../widgets/jd_widgets.dart';
import '../widgets/pixel_ui.dart';
import '../widgets/profile_photo.dart';
import '../widgets/skin.dart';
import '../widgets/space_view.dart';
import '../widgets/wide_layout.dart';
import 'decor_screen.dart';
import 'mission_screen.dart';
import 'records_screen.dart';
import 'room_entry_screen.dart';
import 'room_screen.dart';

/// 앱 첫 화면. 아래 탭으로 홈·챌린지·기록·마이를 오간다.
/// 홈은 혼자 하는 미션과 내 공간만 보여 주고, 친구·방 관련은 모두 챌린지 탭에 둔다.
class HomeScreen extends StatefulWidget {
  const HomeScreen(
      {super.key,
      required this.repository,
      this.account,
      this.rooms,
      this.drafts,
      this.space,
      this.missionsFor = dailyMissions,
      this.pickPhoto = pickPhotoFromDevice});

  final RecordRepository repository;
  final AccountService? account;
  final RoomService? rooms;
  final DraftStore? drafts;

  /// 내 공간 설정·내 미션·편지 저장소. 없으면 기기 저장소를 쓴다.
  final SpaceStore? space;

  /// 그날 홈에 나올 기본 미션. 테스트에서 고정한다.
  final List<Mission> Function(DateTime day) missionsFor;
  final PhotoPicker pickPhoto;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _homeTab = 0;
  static const _challengeTab = 1;
  static const _recordsTab = 2;

  int _tab = _homeTab;
  int _recordsVersion = 0; // 기록 탭을 열 때마다 새로 불러온다
  DateTime? _recordsDay; // 기록 탭에서 처음 고를 날짜

  List<MissionRecord> _records = [];
  bool _loadFailed = false;

  /// 내가 참여 중인 챌린지 방들 (최근에 만든 방부터).
  List<_JoinedRoom> _joined = [];

  /// 최근에 끝났고 아직 다시 하지 않은 방들. 여기서 바로 다시 할 수 있다.
  List<_JoinedRoom> _finished = [];

  late final SpaceStore _space = widget.space ?? SpaceStore();
  SpacePrefs _prefs = const SpacePrefs();

  /// 방금 해낸 미션에 대한 캐릭터 한마디와 방에 생긴 변화.
  String? _reaction;
  String? _change;

  /// 벽 액자에 걸린 사진(가장 최근에 사진을 남긴 기록).
  String? _framePhotoId;
  List<int>? _framePixels;

  bool get _challengeAvailable =>
      widget.account != null && widget.rooms != null;

  @override
  void initState() {
    super.initState();
    widget.account?.addListener(_onAccountChanged);
    _refreshCount();
    _loadPrefs();
    _loadRoom();
    // 초대 QR·링크로 열었으면 바로 참가 흐름을 띄운다 (Google 로그인 후 돌아와도 같은 방으로).
    if (_challengeAvailable && widget.drafts?.invite != null) {
      _tab = _challengeTab;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _newChallenge();
      });
    }
  }

  @override
  void dispose() {
    widget.account?.removeListener(_onAccountChanged);
    super.dispose();
  }

  void _onAccountChanged() {
    if (mounted) setState(() {});
    _loadRoom();
  }

  Future<void> _signIn() async {
    try {
      await widget.account!.signInWithGoogle();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('로그인을 시작하지 못했어요. 다시 시도해 주세요')),
      );
    }
  }

  /// 로그인 전에 함께하기를 누르면 게스트로 바로 참여할지, Google로 로그인할지 고른다.
  /// 게스트로 들어오면 true.
  Future<bool> _askHowToJoin() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('어떻게 참여할까요?'),
        content: const Text(
          '회원가입 없이 닉네임만으로 바로 참여할 수 있어요(테스트용). '
          '게스트 기록은 이 브라우저에서만 이어서 볼 수 있어요.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop('google'),
              child: const Text('Google로 로그인')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop('guest'),
              child: const Text('로그인 없이 참여')),
        ],
      ),
    );
    if (choice == 'google') {
      await _signIn();
      return false;
    }
    if (choice != 'guest') return false;
    try {
      await widget.account!.signInAsGuest();
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('바로 참여하지 못했어요. 잠시 후 다시 시도해 주세요')),
        );
      }
      return false;
    }
  }

  Future<void> _requestDeletion() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('계정 삭제를 요청할까요?'),
        content: const Text(
          '참여 중인 방에서 바로 나가고, 내 인증 사진은 지금부터 아무도 볼 수 없어요. '
          '이미 쌓인 진행도는 방에 남아요. 사진·기록·계정은 7일 안에 실제로 삭제돼요.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('삭제 요청')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final due = await widget.account!.requestDeletion();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('삭제 요청을 접수했어요'),
          content: Text(
              '접수일: ${formatDateTime(DateTime.now())}\n처리 예정일: ${formatDateTime(due.toLocal())}까지'),
          actions: [
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('확인'))
          ],
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('삭제 요청을 보내지 못했어요. 다시 시도해 주세요')),
      );
    }
  }

  /// 챌린지 탭의 친구 줄과 챌린지 카드에 쓸 내 방들. 실패해도 홈은 그대로 쓴다.
  Future<void> _loadRoom() async {
    final rooms = widget.rooms;
    if (rooms == null || !(widget.account?.signedIn ?? false)) {
      if ((_joined.isNotEmpty || _finished.isNotEmpty) && mounted) {
        setState(() {
          _joined = [];
          _finished = [];
        });
      }
      return;
    }
    try {
      final ids = await rooms.myRoomIds();
      final joined = await Future.wait(ids.map((id) async =>
          _JoinedRoom(id, await rooms.summary(id), await rooms.members(id))));
      if (!mounted) return;
      setState(() => _joined = joined);
    } catch (_) {}
    try {
      final ids = await rooms.finishedRoomIds();
      final finished = await Future.wait(ids.map((id) async =>
          _JoinedRoom(id, await rooms.summary(id), const [])));
      if (mounted) setState(() => _finished = finished);
    } catch (_) {}
  }

  /// 친구 챌린지를 쓸 준비: 서버 연결 확인과 로그인(또는 게스트 참여).
  Future<bool> _readyForChallenge() async {
    if (!_challengeAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('지금은 서버에 연결하지 못해 친구 챌린지를 쓸 수 없어요')),
      );
      return false;
    }
    if (widget.account!.signedIn) return true;
    if (!await _askHowToJoin() || !mounted) return false;
    // 로그인한 계정에 이미 참여 중인 방이 있으면 목록에 보이게 한다.
    await _loadRoom();
    return mounted;
  }

  /// 새 챌린지: 방 만들기 또는 초대 코드로 참가 → 그 방 화면.
  Future<void> _newChallenge() async {
    final wasSignedIn = widget.account?.signedIn ?? false;
    if (!await _readyForChallenge() || !mounted) return;
    final invite = widget.drafts?.invite;
    // 방금 로그인했는데 이미 참여 중인 방이 있으면, 초대받은 게 아닌 한 목록을 먼저 보여 준다.
    if (!wasSignedIn && invite == null && _joined.isNotEmpty) return;
    final roomId = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => RoomEntryScreen(rooms: widget.rooms!, inviteCode: invite),
      ),
    );
    if (roomId == null || !mounted) return;
    widget.drafts?.clearInvite();
    await _openRoom(roomId);
  }

  /// 참여 중인 방 하나를 연다.
  Future<void> _openRoom(String roomId) async {
    if (!await _readyForChallenge() || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
          builder: (_) => RoomScreen(rooms: widget.rooms!, roomId: roomId)),
    );
    if (mounted) setState(() {});
    await _loadRoom();
  }

  /// 기기 저장이 끝난 기록을 계정에도 올린다. 로그인 전이면 초안으로 보관된다.
  Future<String> _saveToAccount(MissionRecord record) async {
    final account = widget.account;
    if (account == null) return '기록을 이 기기에 저장했어요';
    try {
      final uploaded = await account.saveRecord(record);
      return uploaded
          ? '기록을 이 기기와 내 계정에 저장했어요'
          : '기록을 이 기기에 저장했어요. 30분 안에 로그인하면 계정에도 저장돼요';
    } catch (_) {
      return '기록을 이 기기에 저장했어요. 계정 저장은 실패했어요';
    }
  }

  Future<void> _refreshCount() async {
    try {
      final records = await widget.repository.loadAll();
      if (!mounted) return;
      setState(() {
        _records = records;
        _loadFailed = false;
        _updateFrame(records);
      });
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await _space.load();
      if (mounted) setState(() => _prefs = prefs);
    } catch (_) {}
  }

  /// 가장 최근에 사진을 남긴 기록이 벽 액자에 걸린다.
  void _updateFrame(List<MissionRecord> records) {
    MissionRecord? latest;
    for (final r in records) {
      if (r.hasPhoto && (latest == null || r.completedAt.isAfter(latest.completedAt))) latest = r;
    }
    if (latest?.id == _framePhotoId) return;
    _framePhotoId = latest?.id;
    _framePixels = latest == null ? null : photoPixels(latest.photo!);
  }

  Future<void> _openMission(Mission mission, {DiscoveryTheme? theme}) async {
    final before = _records.length;
    final saved = await Navigator.of(context).push<MissionRecord>(
      MaterialPageRoute(
        builder: (_) => MissionScreen(
            mission: mission, repository: widget.repository, theme: theme, pickPhoto: widget.pickPhoto),
      ),
    );
    await _refreshCount();
    if (saved == null) return;
    final message = await _saveToAccount(saved.withoutPhoto());
    if (!mounted) return;

    final count = _loadFailed ? before + 1 : _records.length;
    final event = spaceEventAt(count);
    setState(() {
      _reaction = buddyReaction(mission, withPhoto: saved.hasPhoto, seed: count);
      final changes = [
        if (event != null && !event.opensRoom) '${_prefs.decor.roomName(event.roomId)} · ${event.line}',
        if (saved.hasPhoto) '사진이 벽 액자에 걸렸어요',
      ];
      _change = changes.isEmpty ? null : changes.join('\n');
    });
    if (event != null && event.opensRoom) {
      // 새 방이 열리면 고정을 풀어 새 방이 바로 보이게 한다.
      await _space.setPinnedRoom(null);
      await _loadPrefs();
      if (!mounted) return;
      await _showNewRoom(event);
      if (!mounted) return;
    }
    if (event != null && event.roomId == 'bedroom' && event.stage == kDecorMinStage['bedroom']) {
      await _showDecorOpened(count);
      if (!mounted) return;
    }
    final offerSignIn = widget.account != null && !widget.account!.signedIn;
    // 미션을 연달아 하면 알림이 줄줄이 쌓여 아래 탭을 오래 가리므로, 이전 알림은 바로 치운다.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 3),
        content: Text('+$coinsPerMission 코인 · $message'),
        action: offerSignIn
            ? SnackBarAction(label: 'Google 로그인', onPressed: _signIn)
            : null,
      ),
    );
  }

  /// 새 방 문이 열리는 순간. 미리 알려 주지 않았으니 깜짝 선물처럼 보여 준다.
  Future<void> _showNewRoom(SpaceEvent event) {
    final name = _prefs.decor.roomName(event.roomId);
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('문이 열렸어요!', textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 200,
              height: 200 * kRoomArtHeight / kRoomArtWidth,
              child: RoomPicture(roomId: event.roomId, stage: 0, buddy: buddyById(_prefs.buddy)),
            ),
            const SizedBox(height: 12),
            Text('$name${subjectParticle(name)} 생겼어요.\n이름은 연필을 눌러 바꿀 수 있어요.', textAlign: TextAlign.center),
          ],
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('들어가 보기')),
        ],
      ),
    );
  }

  /// 첫 미션으로 상자를 치우면 꾸미기가 열린다. 바로 꾸미러 갈 수 있게 묻는다.
  Future<void> _showDecorOpened(int count) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('꾸미기가 열렸어요!', textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 200,
              height: 200 * kRoomArtHeight / kRoomArtWidth,
              child: RoomPicture(
                  roomId: 'bedroom',
                  stage: kDecorMinStage['bedroom']!,
                  buddy: buddyById(_prefs.buddy),
                  decor: _prefs.decor,
                  night: isNightTime(DateTime.now())),
            ),
            const SizedBox(height: 12),
            Text(
              _prefs.decor.owned.isEmpty
                  ? '상자를 다 치웠어요.\n이제 상점에서 산 걸로 방을 꾸밀 수 있어요.'
                  : '상자를 다 치웠어요.\n미리 사 둔 물건은 보관함에 있어요.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('나중에')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('꾸미러 가기')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    await _openDecor(SpaceState.of(count), 'bedroom', isNightTime(DateTime.now()));
  }

  /// 잠긴 꾸미기를 눌렀을 때: 언제 열리는지 알려 주고, 상점은 미리 구경할 수 있게.
  Future<void> _showDecorLocked(SpaceState state, String roomId, bool night) async {
    final shop = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.lock_rounded, color: JdColors.wood, size: 32),
        title: const Text('아직 잠겨 있어요', textAlign: TextAlign.center),
        content: const Text(
          '오늘의 미션을 하나 해 보세요.\n상자가 치워지면 꾸미기가 열려요.\n\n상점은 지금도 구경하고 미리 사 둘 수 있어요.',
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('상점 구경하기')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('알겠어요')),
        ],
      ),
    );
    if (shop == true && mounted) await _openDecor(state, roomId, night);
  }

  Future<void> _openDecor(SpaceState state, String roomId, bool night) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DecorScreen(
          store: _space,
          decor: _prefs.decor,
          state: state,
          roomId: roomId,
          buddy: buddyById(_prefs.buddy),
          night: night,
          photo: _framePixels,
        ),
      ),
    );
    await _loadPrefs();
  }

  Future<void> _renameRoom(String roomId) async {
    final name = await showRoomNameDialog(context, current: _prefs.decor.roomName(roomId), max: roomNameMax);
    if (name == null || !mounted) return;
    final decor = _prefs.decor.rename(roomId, name);
    setState(() => _prefs = _copyPrefs(decor: decor));
    await _space.saveDecor(decor);
  }

  Future<void> _setHiveView(bool hive) async {
    setState(() => _prefs = _copyPrefs(hiveView: hive));
    await _space.setHiveView(hive);
  }

  /// 벌집 보기에서 방을 누르면 그 방을 고정하고 하나만 보기로 돌아간다.
  Future<void> _pinRoom(String? roomId) async {
    setState(() => _prefs = _copyPrefs(pinnedRoom: roomId, clearPinned: roomId == null, hiveView: false));
    await _space.setPinnedRoom(roomId);
    await _space.setHiveView(false);
  }

  SpacePrefs _copyPrefs(
      {String? pinnedRoom, bool clearPinned = false, bool? hiveView, String? buddy, DecorData? decor}) {
    final p = _prefs;
    return SpacePrefs(
      pinnedRoom: clearPinned ? null : (pinnedRoom ?? p.pinnedRoom),
      hiveView: hiveView ?? p.hiveView,
      buddy: buddy ?? p.buddy,
      customMissions: p.customMissions,
      rerolledOn: p.rerolledOn,
      letters: p.letters,
      decor: decor ?? p.decor,
    );
  }

  Future<void> _chooseBuddy() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text('같이 지낼 친구', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            for (final b in kBuddies)
              ListTile(
                leading: Image.asset(b.asset, width: 44, height: 46, filterQuality: FilterQuality.none),
                title: Text(b.name),
                trailing: b.id == _prefs.buddy ? Icon(Icons.check, color: JdColors.solo) : null,
                onTap: () => Navigator.of(ctx).pop(b.id),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _prefs = _copyPrefs(buddy: picked));
    await _space.setBuddy(picked);
  }

  Future<void> _reroll(DateTime today) async {
    await _space.setRerolled(today);
    await _loadPrefs();
  }

  Future<String?> _askText({required String title, required String hint, required int maxLength, int maxLines = 1}) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: maxLength,
          maxLines: maxLines,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(controller.text.trim()), child: const Text('저장')),
        ],
      ),
    );
  }

  Future<void> _addCustomMission() async {
    final title = await _askText(
        title: '내 미션 추가', hint: '예) 영양제 먹기', maxLength: customMissionTitleMax);
    if (title == null || title.isEmpty || !mounted) return;
    final list = [
      ..._prefs.customMissions,
      Mission.custom('$customMissionPrefix${DateTime.now().microsecondsSinceEpoch}', title),
    ];
    await _space.saveCustomMissions(list);
    await _loadPrefs();
  }

  Future<void> _removeCustomMission(Mission mission) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('이 미션을 목록에서 뺄까요?'),
        content: const Text('지금까지 남긴 기록은 그대로 있어요.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('빼기')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _space.saveCustomMissions(_prefs.customMissions.where((m) => m.id != mission.id).toList());
    await _loadPrefs();
  }

  Future<void> _writeLetter() async {
    final text = await _askText(
        title: '미래의 나에게', hint: '일주일 뒤의 나에게 하고 싶은 말', maxLength: 300, maxLines: 5);
    if (text == null || text.isEmpty || !mounted) return;
    final now = DateTime.now();
    await _space.saveLetters([
      ..._prefs.letters,
      FutureLetter(id: 'letter-${now.microsecondsSinceEpoch}', text: text, writtenAt: now),
    ]);
    await _loadPrefs();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('일주일 뒤에 방 우편함으로 도착해요')),
    );
  }

  Future<void> _openLetter(FutureLetter letter) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('일주일 전의 내가 보낸 편지'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${formatDateTime(letter.writtenAt)}에 썼어요',
                  style: TextStyle(fontSize: 12, color: JdColors.subtle)),
              const SizedBox(height: 12),
              Text(letter.text, style: const TextStyle(fontSize: 15, height: 1.5)),
            ],
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('간직하기')),
        ],
      ),
    );
    await _space.saveLetters([
      for (final l in _prefs.letters) l.id == letter.id ? l.open() : l,
    ]);
    await _loadPrefs();
  }

  /// 주간 날짜 칸을 누르면 그날이 골라진 기록 달력을 연다.
  void _openDay(DateTime day) {
    _recordsDay = day;
    _selectTab(_recordsTab);
  }

  void _selectTab(int index) {
    if (index != _recordsTab) _recordsDay = null;
    if (index == _challengeTab) _loadRoom();
    if (index == _homeTab) _refreshCount();
    setState(() {
      if (index == _recordsTab) _recordsVersion++;
      _tab = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (_tab) {
      _recordsTab => RecordsScreen(
          key: ValueKey(_recordsVersion),
          repository: widget.repository,
          initialDay: _recordsDay,
          onPickMission: () => _selectTab(_homeTab),
          loadChallenges: _challengeAvailable && widget.account!.signedIn ? widget.rooms!.history : null,
          onOpenChallenge: _openRoom,
        ),
      _homeTab => _homeBody(context),
      _challengeTab => _challengeBody(context),
      _ => _MyPage(
          account: widget.account,
          onSignIn: _signIn,
          onDelete: _requestDeletion),
    };
    final wide = isWideLayout(context);
    if (!wide) {
      return Scaffold(
        body: SeaBackdrop(child: body),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: _selectTab,
          destinations: [
            for (final t in _tabs)
              NavigationDestination(icon: t.icon(false), selectedIcon: t.icon(true), label: t.label),
          ],
        ),
      );
    }
    // 넓은 화면: 탭은 왼쪽에 세로로, 홈이 아닌 탭은 읽기 좋은 너비로 가운데에 둔다.
    return Scaffold(
      body: SeaBackdrop(
        child: Row(
          children: [
            NavigationRail(
              selectedIndex: _tab,
              onDestinationSelected: _selectTab,
              labelType: NavigationRailLabelType.all,
              backgroundColor: JdColors.ocean ? Colors.transparent : null,
              groupAlignment: -0.85,
              destinations: [
                for (final t in _tabs)
                  NavigationRailDestination(
                    icon: t.icon(false),
                    selectedIcon: t.icon(true),
                    label: Text(t.label),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                  ),
              ],
            ),
            VerticalDivider(width: 1, thickness: 1, color: JdColors.edge),
            Expanded(
              child: _tab == _homeTab
                  ? body
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: body),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// 아래 탭(좁은 화면)과 왼쪽 탭(넓은 화면)이 함께 쓰는 탭 목록.
  static const _tabs = [
    _TabItem('홈', 0, Icons.check_box_outlined, Icons.check_box),
    _TabItem('챌린지', 1, Icons.groups_outlined, Icons.groups),
    _TabItem('기록', 2, Icons.calendar_month_outlined, Icons.calendar_month),
    _TabItem('마이', 3, Icons.person_outline, Icons.person),
  ];

  Widget _homeBody(BuildContext context) {
    final now = DateTime.now();
    final today = dayOf(now);
    final byDay = recordsByDay(_records);
    final todayRecords = byDay[today] ?? const <MissionRecord>[];
    final todayMissions = todayRecords.map((r) => r.missionId).toSet();
    final away = _loadFailed ? 0 : daysAway(_records, today);
    final state = SpaceState.of(_records.length);
    final shown = state.shownRoom(_prefs.pinnedRoom);
    final buddy = buddyById(_prefs.buddy);
    final rerolled = _prefs.rerolled(today);
    final theme = discoveryThemeFor(today, rerolled: rerolled);
    final letters = _prefs.letters.where((l) => !l.opened && l.arrived(now)).toList();
    final night = isNightTime(now);

    final top = <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${today.month}월 ${today.day}일 ${_weekdays[today.weekday - 1]}요일',
                        style: TextStyle(fontSize: 12, color: JdColors.subtle, letterSpacing: 0.2)),
                    const SizedBox(height: 2),
                    Text('저두잇', style: gameText(size: 24, height: 1.2)),
                  ],
                ),
              ),
              CoinCounter(coins: _prefs.decor.available(state.coins), textKey: const Key('coins')),
            ],
          ),
          if (JdColors.ocean) ...[const SizedBox(height: 10), const SeaWaves()],
          const SizedBox(height: 14),
          if (away >= 2) ...[
            _WelcomeBack(daysAway: away, buddy: buddy),
            const SizedBox(height: 12),
          ],
          _RoomCard(
            state: state,
            shownRoom: shown,
            pinned: _prefs.pinnedRoom != null && state.isOpen(_prefs.pinnedRoom!),
            // 방이 하나뿐일 땐 벌집 보기가 없다.
            hiveView: _prefs.hiveView && state.stages.length > 1,
            buddy: buddy,
            photo: _framePixels,
            line: _reaction ?? buddyIdleLine(state, shown, doneToday: todayRecords.isNotEmpty, night: night),
            night: night,
            decor: _prefs.decor,
            onDecorate: canDecorate(shown, state.stageOf(shown))
                ? () => _openDecor(state, shown, night)
                : () => _showDecorLocked(state, shown, night),
            onRename: () => _renameRoom(shown),
            change: _change,
            letter: letters.isEmpty ? null : letters.first,
            onToggleView: _setHiveView,
            onPickRoom: _pinRoom,
            onUnpin: () => _pinRoom(null),
            onTapBuddy: _chooseBuddy,
            onOpenLetter: _openLetter,
          ),
    ];
    final missionList = <Widget>[
          const SectionTitle(title: '오늘의 미션', note: '하나만 해도 충분해요'),
          _MissionPanel(children: [
            for (final mission in widget.missionsFor(today))
              if (mission.kind == MissionKind.discovery)
                _MissionRow(
                  mission: mission,
                  completed: todayMissions.contains(mission.id),
                  subtitle: '주제: ${theme.title}',
                  onTap: () => _openMission(mission, theme: theme),
                  trailing: rerolled || todayMissions.contains(mission.id)
                      ? null
                      : TinyButton(
                          label: '다른 걸로',
                          icon: Icons.shuffle_rounded,
                          onTap: () => _reroll(today),
                        ),
                )
              else
                _MissionRow(
                  mission: mission,
                  completed: todayMissions.contains(mission.id),
                  onTap: () => _openMission(mission),
                ),
          ]),
          const SizedBox(height: 22),
          SectionTitle(
            title: '내 미션',
            note: '${_prefs.customMissions.length}/$maxCustomMissions',
          ),
          _MissionPanel(children: [
            for (final mission in _prefs.customMissions)
              _MissionRow(
                mission: mission,
                completed: todayMissions.contains(mission.id),
                onTap: () => _openMission(mission),
                trailing: IconButton(
                  tooltip: '내 미션 빼기',
                  icon: const Icon(Icons.close, size: 18),
                  color: JdColors.faint,
                  onPressed: () => _removeCustomMission(mission),
                ),
              ),
            if (_prefs.customMissions.length < maxCustomMissions)
              _AddMissionRow(
                onTap: _addCustomMission,
                hint: _prefs.customMissions.isEmpty ? '매일 하고 싶은 걸 2개까지 넣어 둘 수 있어요.' : null,
              ),
          ]),
    ];
    final weekList = <Widget>[
          _WeekStrip(
            today: today,
            byDay: byDay,
            loadFailed: _loadFailed,
            todayCount: todayRecords.length,
            recordCount: _records.length,
            onRetry: _refreshCount,
            onOpenRecords: () => _selectTab(_recordsTab),
            onOpenDay: _openDay,
          ),
          const SizedBox(height: 14),
    ];
    final letter = _LetterRow(onTap: _writeLetter);

    if (isWideLayout(context)) {
      // 넓은 화면: 왼쪽엔 내 공간과 이번 주, 오른쪽엔 오늘 할 미션을 나란히 둔다.
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 16, 28, 28),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 11,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [...top, const SizedBox(height: 26), ...weekList],
                ),
              ),
              const SizedBox(width: 28),
              Expanded(
                flex: 9,
                child: Padding(
                  padding: const EdgeInsets.only(top: 52),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [...missionList, const SizedBox(height: 26), letter],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          ...top,
          const SizedBox(height: 26),
          ...missionList,
          const SizedBox(height: 26),
          ...weekList,
          const SizedBox(height: 14),
          letter,
        ],
      ),
    );
  }

  /// 챌린지 탭: 친구와 함께하는 것은 모두 여기에 모은다.
  Widget _challengeBody(BuildContext context) {
    final available = _challengeAvailable;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          Row(
            children: [
              const Text('친구와 챌린지',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5)),
              const Spacer(),
              if (available)
                IconButton(
                  tooltip: '새 챌린지',
                  icon: const Icon(Icons.add_circle_outline),
                  onPressed: _joined.length < maxOpenRooms ? _newChallenge : null,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text('혼자 하기 힘든 날엔 친구랑 같이 해 봐요. 원할 때만 써도 괜찮아요.',
              style: TextStyle(fontSize: 13, color: JdColors.subtle)),
          if (JdColors.ocean) ...[const SizedBox(height: 12), const SeaWaves()],
          const SizedBox(height: 16),
          if (!available)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('지금은 서버에 연결하지 못해 친구 챌린지를 쓸 수 없어요.',
                    style: TextStyle(fontSize: 13)),
              ),
            )
          else ...[
            for (final j in _joined) ...[
              _ChallengeCard(
                room: j.summary,
                members: j.members,
                signedIn: true,
                invited: false,
                onTap: () => _openRoom(j.id),
              ),
              const SizedBox(height: 10),
            ],
            if (_joined.length < maxOpenRooms)
              _ChallengeCard(
                room: null,
                another: _joined.isNotEmpty,
                signedIn: widget.account!.signedIn,
                invited: widget.drafts?.invite != null,
                onTap: _newChallenge,
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('챌린지는 한 번에 $maxOpenRooms개까지 함께할 수 있어요. 하나가 끝나면 새로 시작해 보세요.',
                    style: TextStyle(fontSize: 13, color: JdColors.subtle)),
              ),
            if (_finished.isNotEmpty) ...[
              const SizedBox(height: 24),
              const Text('최근에 끝난 챌린지',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('결과를 보고, 같은 친구들과 바로 다시 할 수 있어요. 지난 챌린지는 모두 기록 탭에 있어요.',
                  style: TextStyle(fontSize: 13, color: JdColors.subtle)),
              const SizedBox(height: 10),
              for (final j in _finished) ...[
                _ChallengeCard(
                  room: j.summary,
                  signedIn: true,
                  invited: false,
                  onTap: () => _openRoom(j.id),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

/// 탭 하나의 이름과 아이콘. 바다 스킨이면 도트 아이콘을 쓴다.
class _TabItem {
  const _TabItem(this.label, this.index, this.outlined, this.filled);
  final String label;
  final int index;
  final IconData outlined;
  final IconData filled;

  Widget icon(bool selected) => JdColors.ocean
      ? SeaTabIcon(index: index, selected: selected)
      : Icon(selected ? filled : outlined);
}

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// 며칠 쉬다 돌아왔을 때. 쉰 날을 탓하지 않고 반겨 준다.
class _WelcomeBack extends StatelessWidget {
  const _WelcomeBack({required this.daysAway, required this.buddy});

  final int daysAway;
  final Buddy buddy;

  @override
  Widget build(BuildContext context) {
    return PixelPanel(
      color: JdColors.cream,
      border: JdColors.woodLight,
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Image.asset(buddy.asset, width: 33, height: 35, filterQuality: FilterQuality.none),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('다시 와줘서 반가워요',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: JdColors.woodText)),
                const SizedBox(height: 4),
                Text('쉬었던 날도 괜찮아요. 그동안 채운 방은 그대로예요.\n오늘은 제일 쉬운 거 하나만 해 볼까요?',
                    style: TextStyle(fontSize: 13, height: 1.45, color: JdColors.subtle)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 방 카드 위의 작은 도트 버튼 판.
class _CardButton extends StatelessWidget {
  const _CardButton({required this.child, this.onTap, this.light = false, this.padding});

  final Widget child;
  final VoidCallback? onTap;

  /// 나무색으로 눈에 띄게 (꾸미기).
  final bool light;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final shape = PixelBorder(
      step: 2,
      steps: 1,
      side: BorderSide(color: light ? JdColors.wood : const Color(0x33FFFFFF), width: 1.5),
    );
    return Material(
      color: light ? JdColors.woodLight : JdColors.roomNavyDeep.withValues(alpha: 0.75),
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Padding(padding: padding ?? const EdgeInsets.symmetric(horizontal: 10, vertical: 7), child: child),
      ),
    );
  }
}

/// 홈 맨 위 내 공간 카드. 하나만 보기 / 벌집 보기를 오른쪽 위 아이콘으로 바꾼다.
class _RoomCard extends StatelessWidget {
  const _RoomCard({
    required this.state,
    required this.shownRoom,
    required this.pinned,
    required this.hiveView,
    required this.buddy,
    required this.photo,
    required this.line,
    required this.change,
    required this.letter,
    required this.onToggleView,
    required this.onPickRoom,
    required this.onUnpin,
    required this.onTapBuddy,
    required this.onOpenLetter,
    required this.night,
    required this.decor,
    required this.onDecorate,
    required this.onRename,
  });

  final SpaceState state;
  final String shownRoom;
  final bool pinned;
  final bool hiveView;
  final Buddy buddy;
  final List<int>? photo;
  final String line;
  final String? change;
  final FutureLetter? letter;
  final ValueChanged<bool> onToggleView;
  final ValueChanged<String> onPickRoom;
  final VoidCallback onUnpin;
  final VoidCallback onTapBuddy;
  final ValueChanged<FutureLetter> onOpenLetter;
  final bool night;
  final DecorData decor;
  final VoidCallback onDecorate;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    final bg = night ? JdColors.roomNavyDeep : JdColors.roomNavy;
    return GamePanel(
      color: bg,
      lip: JdColors.roomNavyDeep,
      step: 4,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 위쪽 줄: 방 이름 · 꾸미기 · 보기 바꾸기
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 0),
            child: Row(
              children: [
                // 이름 쪽이 남는 자리를 다 가져가서 꾸미기·보기 버튼이 오른쪽 끝에 붙는다.
                Expanded(
                  child: Row(
                    children: [
                Flexible(
                  child: hiveView
                      ? Text('내 공간', style: gameText(size: 14, color: Colors.white))
                      : RoomNameButton(name: decor.roomName(shownRoom), onDark: true, size: 14, onTap: onRename),
                ),
                if (!hiveView && pinned) ...[
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: onUnpin,
                    child: const Tooltip(
                      message: '고정 풀기',
                      child: Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(Icons.push_pin, size: 14, color: Color(0xCCFFFFFF)),
                      ),
                    ),
                  ),
                ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (!hiveView)
                  canDecorate(shownRoom, state.stageOf(shownRoom))
                      ? GameButton(
                          small: true,
                          label: '꾸미기',
                          icon: TabGlyphs.furniture(size: 12),
                          onTap: onDecorate,
                        )
                      // 아직 잠긴 꾸미기: 흐린 색에 자물쇠. 누르면 언제 열리는지 알려 준다.
                      : GameButton(
                          key: const Key('decorLocked'),
                          small: true,
                          label: '꾸미기',
                          icon: const Icon(Icons.lock_rounded, size: 13, color: Color(0xFF5E564F)),
                          color: const Color(0xFFADA59B),
                          lip: const Color(0xFF6F675F),
                          textColor: const Color(0xFF5E564F),
                          onTap: onDecorate,
                        ),
                if (state.stages.length > 1) ...[
                  const SizedBox(width: 6),
                  _CardButton(
                  padding: const EdgeInsets.all(3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ViewButton(
                        tooltip: '하나만 보기',
                        selected: !hiveView,
                        hive: false,
                        onTap: () => onToggleView(false),
                      ),
                      const SizedBox(width: 2),
                      _ViewButton(
                        tooltip: '벌집 보기',
                        selected: hiveView,
                        hive: true,
                        onTap: () => onToggleView(true),
                      ),
                    ],
                  ),
                ),
                ],
              ],
            ),
          ),
          Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: hiveView ? 340 : 250),
                    child: hiveView
                        ? HivePicture(
                            state: state,
                            buddy: buddy,
                            shownRoom: shownRoom,
                            photo: photo,
                            onTapRoom: onPickRoom,
                            night: night,
                            decor: decor,
                          )
                        : RoomPicture(
                            roomId: shownRoom,
                            stage: state.stageOf(shownRoom),
                            buddy: buddy,
                            photo: photo,
                            night: night,
                            decor: decor,
                          ),
                  ),
                ),
              ),
              if (letter != null)
                Positioned(
                  right: 12,
                  top: 4,
                  child: _CardButton(
                    light: true,
                    onTap: () => onOpenLetter(letter!),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.mail, size: 14, color: JdColors.togetherText),
                        const SizedBox(width: 4),
                        Text('편지가 왔어요',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: JdColors.togetherText)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          // 캐릭터 혼잣말: 말풍선 꼬리가 위(방)를 가리킨다.
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: _BuddyBubble(buddy: buddy, line: line, change: change, onTap: onTapBuddy),
          ),
        ],
      ),
    );
  }
}

/// 캐릭터 말풍선. 누르면 캐릭터를 바꾼다.
class _BuddyBubble extends StatelessWidget {
  const _BuddyBubble({required this.buddy, required this.line, required this.change, required this.onTap});

  final Buddy buddy;
  final String line;
  final String? change;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shape = PixelBorder(step: 3, steps: 1, side: BorderSide(color: JdColors.edgeStrong, width: 1.5));
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Material(
          color: JdColors.cream,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 12, 9),
              child: Row(
                children: [
                  Image.asset(buddy.asset, width: 22, height: 23, filterQuality: FilterQuality.none),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(line, style: TextStyle(fontSize: 13, height: 1.35, color: JdColors.ink)),
                        if (change != null)
                          Text(change!,
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: JdColors.leafDeep)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),
        ),
        // 꼬리: 도트 계단 삼각형. 말풍선 테두리를 덮어 이어 보이게 한다.
        Positioned(
          left: 18,
          top: 0,
          child: IgnorePointer(
            child: PixelGlyph(
              rows: const ['...oo...', '..occo..', '.occcco.', 'occccccco'],
              palette: {'c': JdColors.cream, 'o': JdColors.outline},
              size: 10,
            ),
          ),
        ),
      ],
    );
  }
}

class _ViewButton extends StatelessWidget {
  const _ViewButton({required this.tooltip, required this.selected, required this.hive, required this.onTap});

  final String tooltip;
  final bool selected;
  final bool hive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: 28,
          height: 24,
          decoration: ShapeDecoration(
            color: selected ? JdColors.cream : Colors.transparent,
            shape: const PixelBorder(step: 2, steps: 1),
          ),
          child: CustomPaint(
            painter: _HexIconPainter(hive: hive, color: selected ? JdColors.roomNavy : const Color(0xFFB9C6D6)),
          ),
        ),
      ),
    );
  }
}

/// 육각형 하나(하나만 보기) 또는 세 개(벌집 보기) 아이콘.
class _HexIconPainter extends CustomPainter {
  _HexIconPainter({required this.hive, required this.color});

  final bool hive;
  final Color color;

  void _hex(Canvas canvas, Offset c, double r, Paint paint) {
    final path = Path();
    for (var i = 0; i < 6; i++) {
      final a = (60.0 * i - 90) * 3.141592653589793 / 180;
      final p = c + Offset(r * _cos(a), r * _sin(a));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  static double _cos(double a) => math.cos(a);
  static double _sin(double a) => math.sin(a);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = hive ? 1.4 : 1.8;
    final c = size.center(Offset.zero);
    if (!hive) {
      _hex(canvas, c, 8, paint);
      return;
    }
    const r = 4.6;
    const w = r * 1.732;
    _hex(canvas, c + const Offset(-w / 2, -r * 0.75), r, paint);
    _hex(canvas, c + const Offset(w / 2, -r * 0.75), r, paint);
    _hex(canvas, c + const Offset(0, r * 0.75), r, paint);
  }

  @override
  bool shouldRepaint(_HexIconPainter old) => old.hive != hive || old.color != color;
}

/// 같은 방 참가자 동그라미 줄. 방이 없으면 나와 초대 버튼만 보인다.
/// 내가 참여 중인 방과 그 방의 참가자들.
class _JoinedRoom {
  const _JoinedRoom(this.id, this.summary, this.members);

  final String id;
  final RoomSummary summary;
  final List<RoomMember> members;
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.today,
    required this.byDay,
    required this.loadFailed,
    required this.todayCount,
    required this.recordCount,
    required this.onRetry,
    required this.onOpenRecords,
    required this.onOpenDay,
  });

  final DateTime today;
  final Map<DateTime, List<MissionRecord>> byDay;
  final bool loadFailed;
  final int todayCount;
  final int recordCount;
  final VoidCallback onRetry;
  final VoidCallback onOpenRecords;
  final ValueChanged<DateTime> onOpenDay;

  @override
  Widget build(BuildContext context) {
    final monday = today.subtract(Duration(days: today.weekday - 1));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          title: '${today.year}년 ${today.month}월',
          trailing: InkWell(
            onTap: loadFailed ? onRetry : onOpenRecords,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    loadFailed ? '다시 불러오기' : '전체 기록 $recordCount개 보기',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: JdColors.woodText),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 18, color: JdColors.woodText),
                ],
              ),
            ),
          ),
        ),
        PixelPanel(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(child: _day(monday.add(Duration(days: i)), _weekdays[i])),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                child: Divider(height: 1, color: JdColors.seam),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        loadFailed ? '기록을 불러오지 못했어요' : '오늘 $todayCount번 완료',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: JdColors.ink),
                      ),
                    ),
                    if (!loadFailed) _Legend(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _day(DateTime day, String dow) {
    final records = byDay[day] ?? const <MissionRecord>[];
    final missions = records.map((r) => r.missionId).toSet().length;
    final isToday = day == today;
    final future = day.isAfter(today);
    final strong = isToday ? JdColors.ink : JdColors.faint;
    return InkWell(
      onTap: future ? null : () => onOpenDay(day),
      child: Column(
        children: [
          Text(dow, style: TextStyle(fontSize: 11, color: strong, fontWeight: isToday ? FontWeight.w800 : FontWeight.w400)),
          const SizedBox(height: 6),
          _DayCell(count: missions, full: missions >= kDailyMissionCount, today: isToday, future: future),
          const SizedBox(height: 5),
          Text('${day.day}',
              style: TextStyle(fontSize: 12, color: strong, fontWeight: isToday ? FontWeight.w800 : FontWeight.w400)),
        ],
      ),
    );
  }
}

/// 날짜 칸: 아무것도 안 한 날은 빈 칸, 하면 나무색이 짙어지고, 다 하면 초록 체크.
class _DayCell extends StatelessWidget {
  const _DayCell({required this.count, required this.full, required this.today, required this.future});

  final int count;
  final bool full;
  final bool today;
  final bool future;

  @override
  Widget build(BuildContext context) {
    const size = 32.0;
    final done = count > 0 && !future;
    final Color bg = !done ? JdColors.paper : (full ? JdColors.leaf : (count >= 2 ? JdColors.wood : JdColors.woodLight));
    final Color edge = today ? JdColors.ink : (done ? Colors.transparent : JdColors.seam);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: bg,
        shape: PixelBorder(step: 3, steps: 1, side: BorderSide(color: edge, width: today ? 2 : 1.5)),
      ),
      child: !done
          ? null
          : full
              ? const PixelGlyph(rows: PixelCheck.markRows, palette: {'w': Colors.white}, size: 18)
              : Text('$count',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: count >= 2 ? Colors.white : JdColors.woodText)),
    );
  }
}

/// 날짜 칸 색 설명.
class _Legend extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    Widget swatch(Color c) => Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(left: 3),
          decoration: ShapeDecoration(color: c, shape: const PixelBorder(step: 1.5, steps: 1)),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('적게', style: TextStyle(fontSize: 11, color: JdColors.faint)),
        const SizedBox(width: 2),
        swatch(JdColors.woodLight),
        swatch(JdColors.wood),
        swatch(JdColors.leaf),
        const SizedBox(width: 4),
        Text('다', style: TextStyle(fontSize: 11, color: JdColors.faint)),
      ],
    );
  }
}

/// 미션 줄을 묶는 판. 줄 사이에 얇은 선을 넣는다.
class _MissionPanel extends StatelessWidget {
  const _MissionPanel({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return PixelPanel(
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 52, color: JdColors.seam),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _MissionRow extends StatelessWidget {
  const _MissionRow(
      {required this.mission,
      required this.completed,
      required this.onTap,
      this.subtitle,
      this.trailing});

  final Mission mission;
  final bool completed;
  final VoidCallback onTap;

  /// 제목 아래 한 줄 (예: 오늘의 발견 주제).
  final String? subtitle;

  /// 오른쪽 끝 버튼. 없으면 타이머 시간을 보여 준다.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 58),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
          child: Row(
            children: [
              PixelCheck(checked: completed),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(mission.title,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: completed ? FontWeight.w400 : FontWeight.w600,
                            color: completed ? JdColors.faint : JdColors.ink,
                            decoration: completed ? TextDecoration.lineThrough : null,
                            decorationColor: JdColors.seamDark)),
                    if (completed)
                      Text('오늘 완료했어요 · 다시 해도 좋아요',
                          style: TextStyle(fontSize: 12, color: JdColors.faint))
                    else if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle!,
                            style: TextStyle(fontSize: 12, color: JdColors.woodText, fontWeight: FontWeight.w600)),
                      ),
                  ],
                ),
              ),
              if (trailing != null)
                trailing!
              else if (mission.timerMinutes != null)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.timer_outlined, size: 14, color: JdColors.faint),
                      const SizedBox(width: 3),
                      Text('${mission.timerMinutes}분',
                          style: TextStyle(fontSize: 12, color: JdColors.faint)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 내 미션 추가 줄. 비어 있으면 설명을 함께 보여 준다.
class _AddMissionRow extends StatelessWidget {
  const _AddMissionRow({required this.onTap, this.hint});
  final VoidCallback onTap;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: ShapeDecoration(
                shape: PixelBorder(step: 2, steps: 1, side: BorderSide(color: JdColors.seamDark, width: 1.5)),
              ),
              child: Icon(Icons.add, size: 16, color: JdColors.woodText),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('내 미션 추가',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: JdColors.woodText)),
                  if (hint != null)
                    Text(hint!, style: TextStyle(fontSize: 12, color: JdColors.faint)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 미래의 나에게 편지 쓰기.
class _LetterRow extends StatelessWidget {
  const _LetterRow({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      depth: 3,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              PixelGlyph(
                rows: const [
                  'oooooooooo',
                  'owwwwwwwwo',
                  'oowwwwwwoo',
                  'owowwwwowo',
                  'owwoooowwo',
                  'owwwwwwwwo',
                  'oooooooooo',
                ],
                palette: {'o': JdColors.woodText, 'w': JdColors.cream},
                size: 16,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('미래의 나에게 편지 쓰기',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: JdColors.ink)),
                    Text('일주일 뒤에 방으로 도착해요', style: TextStyle(fontSize: 12, color: JdColors.faint)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: JdColors.faint),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChallengeCard extends StatelessWidget {
  const _ChallengeCard(
      {required this.room,
      required this.signedIn,
      required this.invited,
      required this.onTap,
      this.members = const [],
      this.another = false});

  final RoomSummary? room;

  /// 이 방에 함께 있는 사람들. 카드 아래에 작은 얼굴로 보여 준다.
  final List<RoomMember> members;

  /// 이미 참여 중인 방이 있고, 하나 더 시작하는 카드.
  final bool another;
  final bool signedIn;
  final bool invited;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final r = room;
    final status = r?.statusAt(DateTime.now());
    final showProgress =
        status == RoomStatus.active || status == RoomStatus.finished;
    final String title;
    final String detail;
    if (r != null) {
      title = roomStatusTitle(status!);
      detail = showProgress
          ? '${r.challengeName} · 목표 ${r.earned} / ${r.goal ?? r.totalElements}회'
          : '${r.challengeName} · 방에 들어가서 확인해 보세요';
    } else if (invited) {
      title = '초대받은 방이 있어요';
      detail = signedIn ? '눌러서 참가해 보세요' : '로그인 없이 닉네임만으로 참가할 수 있어요';
    } else if (another) {
      title = '챌린지 하나 더 시작하기';
      detail = '새 방을 만들거나 초대 코드로 다른 방에 참가해요';
    } else {
      title = '친구와 함께 챌린지';
      detail = signedIn ? '정리·책 읽기·운동 등 할 일과 기간을 정해 함께 해요' : '로그인 없이도 친구를 초대할 수 있어요';
    }
    return Material(
      color: JdColors.cream,
      shape: JdShapes.card,
      child: InkWell(
        onTap: onTap,
        customBorder: JdShapes.card,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(r == null ? Icons.add_circle_outline : challengeIcon(r.kind), color: JdColors.together),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(detail,
                        style: TextStyle(
                            fontSize: 13, color: JdColors.subtle)),
                    if (showProgress && (r!.goal ?? r.totalElements) > 0) ...[
                      const SizedBox(height: 10),
                      PixelBar(
                        value: r.earned / (r.goal ?? r.totalElements),
                        color: JdColors.together,
                      ),
                    ],
                    if (r != null && members.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _MemberLine(members: members, roomId: r.id),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: JdColors.subtle),
            ],
          ),
        ),
      ),
    );
  }
}

/// 챌린지 카드 아래 함께하는 사람 줄: 작은 얼굴과 "철수와 함께".
class _MemberLine extends StatelessWidget {
  const _MemberLine({required this.members, required this.roomId});

  final List<RoomMember> members;
  final String roomId;

  @override
  Widget build(BuildContext context) {
    final friends = members.where((m) => !m.isMe).map((m) => m.displayName).toList();
    final text = friends.isEmpty
        ? '친구를 초대해 보세요'
        : friends.length <= 2
            ? '${friends.join(', ')}와 함께'
            : '${friends.take(2).join(', ')} 외 ${friends.length - 2}명과 함께';
    return Row(
      children: [
        for (final (i, m) in members.take(4).indexed)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: ExcludeSemantics(child: FriendAvatar(name: m.nickname, index: i, size: 26, roomId: roomId, nicknameNo: m.nicknameNo)),
          ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: JdColors.subtle)),
        ),
      ],
    );
  }
}

class _MyPage extends StatelessWidget {
  const _MyPage(
      {required this.account,
      required this.onSignIn,
      required this.onDelete});

  final AccountService? account;
  final VoidCallback onSignIn;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final account = this.account;
    final scope = JdSkinScope.maybeOf(context);
    return Scaffold(
      backgroundColor: JdColors.ocean ? Colors.transparent : null,
      appBar: AppBar(title: const Text('마이'), backgroundColor: JdColors.ocean ? Colors.transparent : null),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          if (scope != null) ...[
            _SkinPicker(current: scope.skin, onPick: scope.onChange),
            const SizedBox(height: 20),
          ],
          if (account == null)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('기록은 이 기기·브라우저에만 저장돼요.',
                    style: TextStyle(fontSize: 13)),
              ),
            )
          else
            ListenableBuilder(
              listenable: account,
              builder: (context, _) => _AccountCard(
                  account: account, onSignIn: onSignIn, onDelete: onDelete),
            ),
          if (account != null && ProfilePhotos.instance != null)
            ListenableBuilder(
              listenable: account,
              builder: (context, _) => account.signedIn
                  ? Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: ProfilePhotoCard(photos: ProfilePhotos.instance!),
                    )
                  : const SizedBox.shrink(),
            ),
          if (buildLabel.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('앱 버전 $buildLabel',
                key: const Key('buildLabel'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// 마이 탭 테마 고르기. 고르면 바로 앱 전체 모양이 바뀌고 이 기기에 저장된다.
class _SkinPicker extends StatelessWidget {
  const _SkinPicker({required this.current, required this.onPick});

  final JdSkin current;
  final ValueChanged<JdSkin> onPick;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('테마', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: JdColors.ink)),
        const SizedBox(height: 4),
        Text('고르면 바로 바뀌고, 이 기기에 저장돼요.', style: TextStyle(fontSize: 13, color: JdColors.subtle)),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final skin in JdSkin.values) ...[
              if (skin != JdSkin.values.first) const SizedBox(width: 12),
              Expanded(child: _SkinOption(skin: skin, selected: skin == current, onTap: () => onPick(skin))),
            ],
          ],
        ),
      ],
    );
  }
}

class _SkinOption extends StatelessWidget {
  const _SkinOption({required this.skin, required this.selected, required this.onTap});

  final JdSkin skin;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = skin == JdSkin.ocean ? JdPalette.oceanSkin : JdPalette.woodSkin;
    final shape = PixelBorder(
        step: 3, steps: 2, side: BorderSide(color: selected ? JdColors.woodText : JdColors.edge, width: selected ? 2.5 : 1.5));
    return Semantics(
      selected: selected,
      button: true,
      label: '${skin.label} 테마',
      excludeSemantics: true,
      child: Material(
        key: Key('skin-${skin.name}'),
        color: JdColors.cream,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 그 스킨의 바탕·판·버튼을 작게 보여 준다.
                Container(
                  height: 72,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: skin == JdSkin.ocean
                          ? const [Color(0xFFEAF6F8), Color(0xFFC4E4EB)]
                          : [p.paper, p.paperDeep],
                    ),
                    border: Border.all(color: p.edge, width: 1.5),
                  ),
                  padding: const EdgeInsets.all(8),
                  child: Stack(
                    children: [
                      Align(
                        alignment: Alignment.topLeft,
                        child: skin == JdSkin.ocean
                            ? const SeaShark(size: 20)
                            : const PixelCoin(size: 20),
                      ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          height: 18,
                          decoration: BoxDecoration(
                            color: skin == JdSkin.ocean ? null : p.together,
                            gradient: skin == JdSkin.ocean
                                ? const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    stops: [0, 0.45, 0.45, 1],
                                    colors: [Color(0xFFE9F7FA), Color(0xFFE9F7FA), Color(0xFF7CCBDD), Color(0xFF3896B2)],
                                  )
                                : null,
                            border: Border.all(
                                color: skin == JdSkin.ocean ? const Color(0xFF4E93A6) : p.edgeStrong, width: 1.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(skin.label,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: JdColors.ink)),
                    ),
                    if (selected) Icon(Icons.check_circle, size: 18, color: JdColors.woodText),
                  ],
                ),
                Text(skin.description, style: TextStyle(fontSize: 12, color: JdColors.subtle)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool> _confirmGuestSignOut(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('게스트에서 로그아웃할까요?'),
      content: const Text('로그아웃하면 이 게스트 계정으로 다시 들어올 수 없어요. 참여 중인 방도 다시 볼 수 없어요.'),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('취소')),
        FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('로그아웃')),
      ],
    ),
  );
  return ok ?? false;
}

class _AccountCard extends StatelessWidget {
  const _AccountCard(
      {required this.account, required this.onSignIn, required this.onDelete});

  final AccountService account;
  final VoidCallback onSignIn;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: account.signedIn
            ? Row(
                children: [
                  Expanded(
                    child: Text(
                      account.isGuest
                          ? '게스트로 참여 중이에요 (테스트).\n이 브라우저에서만 이어서 쓸 수 있어요.'
                          : '${account.email ?? 'Google 계정'}로 로그인했어요.\n기록이 내 계정에도 저장돼요.',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: '계정',
                    onSelected: (v) async {
                      if (v != 'out') return onDelete();
                      // 게스트는 로그아웃하면 같은 계정으로 다시 들어올 방법이 없다.
                      if (account.isGuest && !await _confirmGuestSignOut(context)) return;
                      await account.signOut();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'out', child: Text('로그아웃')),
                      PopupMenuItem(value: 'delete', child: Text('계정 삭제 요청')),
                    ],
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '로그인하면 기록을 계정에 저장하고 친구와 방을 만들 수 있어요.',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: onSignIn,
                    icon: const Icon(Icons.login),
                    label: const Text('Google로 로그인'),
                  ),
                ],
              ),
      ),
    );
  }
}
