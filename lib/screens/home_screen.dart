import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config.dart';
import '../models/buddy.dart';
import '../models/decor.dart';
import '../models/mission.dart';
import '../models/mission_plan.dart';
import '../models/mission_record.dart';
import '../models/return_days.dart';
import '../models/room.dart';
import '../models/space.dart';
import '../models/space_art.dart';
import '../services/account_service.dart';
import '../services/draft_store.dart';
import '../services/mission_store.dart';
import '../services/profile_photos.dart';
import '../services/room_service.dart';
import '../services/record_repository.dart';
import '../services/space_store.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/single_flight.dart';
import '../utils/photo.dart';
import '../widgets/challenge_list.dart';
import '../widgets/jd_dialog.dart';
import '../widgets/jd_widgets.dart';
import '../widgets/mission_parts.dart';
import '../widgets/pixel_ui.dart';
import '../widgets/profile_photo.dart';
import '../widgets/skin.dart';
import '../widgets/space_view.dart';
import '../utils/heavy.dart';
import 'decor_screen.dart';
import 'letters_screen.dart';
import 'mission_picker.dart';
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
      this.missionStore,
      this.missionsFor,
      this.pickPhoto = pickPhotoFromDevice,
      this.takePhoto = takePhotoWithCamera});

  final RecordRepository repository;
  final AccountService? account;
  final RoomService? rooms;
  final DraftStore? drafts;

  /// 내 공간 설정·내 미션·편지 저장소. 없으면 기기 저장소를 쓴다.
  final SpaceStore? space;

  /// 오늘의 미션·추천 습관·진행 중 타이머 저장소. 없으면 기기 저장소를 쓴다.
  final MissionStore? missionStore;

  /// 그날 추천 칸 3개를 고정한다 (테스트용). 없으면 규칙 기반 추천.
  final List<Mission> Function(DateTime day)? missionsFor;
  final PhotoPicker pickPhoto;
  final PhotoPicker takePhoto;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const _homeTab = 0;
  static const _challengeTab = 1;
  static const _recordsTab = 2;

  int _tab = _homeTab;
  int _recordsVersion = 0; // 기록 탭을 열 때마다 새로 불러온다
  DateTime? _recordsDay; // 기록 탭에서 처음 고를 날짜

  List<MissionRecord> _records = [];
  bool _recordsLoaded = false;
  bool _loadFailed = false;

  /// 내가 참여 중인 챌린지 방들 (최근에 만든 방부터).
  List<JoinedRoom> _joined = [];

  /// 챌린지 목록 필터
  ChallengeFilter _challengeFilter = ChallengeFilter.all;

  /// 최근에 끝났고 아직 다시 하지 않은 방들. 여기서 바로 다시 할 수 있다.
  List<JoinedRoom> _finished = [];

  late final SpaceStore _space = widget.space ?? SpaceStore();
  SpacePrefs _prefs = const SpacePrefs();

  late final MissionStore _missions = widget.missionStore ?? MissionStore();
  static const _recommender = MissionRecommender();

  /// 오늘의 미션. 그날 처음 열 때 만들어 저장하고, 다시 열어도 그대로 쓴다.
  DailyPlan? _plan;

  /// 타이머·산책이 진행 중인 미션.
  Set<String> _running = const {};
  bool _planBusy = false;

  /// 방금 해낸 미션에 대한 캐릭터 한마디와 방에 생긴 변화.
  String? _reaction;

  /// 앱을 처음 연 날이면 캐릭터가 첫인사를 한다. 다음에 열 때부터는 하지 않는다.
  bool _firstVisit = false;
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
    _roomsAccount = _accountKey;
    WidgetsBinding.instance.addObserver(this);
    _start();
    _checkFirstVisit();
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
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _checkFirstVisit() async {
    try {
      if (await _space.welcomed()) return;
      await _space.setWelcomed();
      if (mounted) setState(() => _firstVisit = true);
    } catch (_) {}
  }

  Future<void> _start() async {
    await Future.wait([_refreshCount(), _loadPrefs()]);
    await _ensurePlan();
  }

  /// 앱에 돌아오면 날짜가 바뀌었는지 보고 오늘의 미션을 새로 만든다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _start();
  }

  /// 오늘 날짜의 미션이 없으면 만든다. 있으면 지운 내 미션만 정리한다.
  Future<void> _ensurePlan() async {
    if (_planBusy) return;
    _planBusy = true;
    try {
      final now = DateTime.now();
      final today = dayOf(now);
      var plan = _plan ?? await _missions.loadPlan();
      if (plan == null || !plan.isFor(today)) {
        var stats = await _missions.loadStats();
        plan = _recommender.build(
          day: today,
          records: _records,
          mine: _prefs.customMissions,
          stats: stats,
          fixed: widget.missionsFor?.call(today),
        );
        stats = stats.shown(plan.day, [
          for (final s in plan.slots)
            if (s.source == SlotSource.recommended) s.missionId
        ]);
        await _missions.saveStats(stats);
        await _missions.savePlan(plan);
      } else {
        // 목록에서 지운 내 미션은 아직 안 했으면 오늘의 미션에서도 뺀다.
        final known = {for (final m in _prefs.customMissions) m.id};
        final kept = [
          for (final s in plan.slots)
            if (!s.missionId.startsWith(customMissionPrefix) ||
                known.contains(s.missionId) ||
                rewardedOn(_records, s.missionId, today))
              s
        ];
        if (kept.length != plan.slots.length) {
          plan = plan.copyWith(slots: kept);
          await _missions.savePlan(plan);
        }
      }
      final running = await _missions.runningSessions();
      // 오늘의 미션과 진행 중인 미션이 그대로면 다시 그릴 것이 없다.
      final samePlan = _plan != null && jsonEncode(_plan!.toJson()) == jsonEncode(plan.toJson());
      final sameRunning = _running.length == running.length && _running.containsAll(running);
      if (mounted && !(samePlan && sameRunning)) {
        setState(() {
          _plan = plan;
          _running = running;
        });
      }
    } catch (_) {
      // 저장소를 못 읽어도 기본 미션으로 홈은 그대로 보여 준다.
      if (mounted && _plan == null) {
        final today = dayOf(DateTime.now());
        final fixed = (widget.missionsFor ?? dailyMissions)(today);
        setState(() => _plan = _recommender.build(day: today, records: const [], fixed: fixed));
      }
    } finally {
      _planBusy = false;
    }
  }

  Future<void> _savePlan(DailyPlan plan) async {
    setState(() => _plan = plan);
    try {
      await _missions.savePlan(plan);
    } catch (_) {}
  }

  /// 슬롯에 해당하는 미션. 지운 내 미션이면 기록에 남은 이름으로 만든다.
  Mission? _missionOf(PlanSlot slot) {
    final known = missionById(slot.missionId);
    if (known != null) return known;
    for (final m in _prefs.customMissions) {
      if (m.id == slot.missionId) return m;
    }
    for (final r in _records) {
      if (r.missionId == slot.missionId) return Mission.custom(id: r.missionId, title: r.title ?? '내 미션');
    }
    return null;
  }

  bool _doneToday(String missionId) => rewardedOn(_records, missionId, DateTime.now());

  /// 컨디션을 고르면 아직 안 한 추천 미션을 그 컨디션에 맞게 다시 고른다.
  Future<void> _setCondition(Condition? condition) async {
    final plan = _plan;
    if (plan == null) return;
    final today = dayOf(DateTime.now());
    final stats = await _missions.loadStats();
    final slots = [...plan.slots];
    if (widget.missionsFor == null) {
      for (var i = 0; i < slots.length; i++) {
        final s = slots[i];
        if (s.source != SlotSource.recommended || s.group == null || _doneToday(s.missionId)) continue;
        final next = _recommender.pick(
          group: s.group!,
          day: today,
          condition: condition,
          records: _records,
          stats: stats,
          exclude: {for (final o in slots) if (o.missionId != s.missionId) o.missionId, ...plan.swapped},
          salt: s.group!.index,
        );
        if (next != null) slots[i] = PlanSlot(missionId: next.id, group: s.group);
      }
    }
    await _savePlan(DailyPlan(
      day: plan.day,
      slots: [for (final s in slots) _doneToday(s.missionId) ? s : s.copyWith(clearLevel: true)],
      condition: condition,
      swapped: plan.swapped,
    ));
  }

  /// 추천 미션 하나를 같은 갈래의 다른 미션으로 바꾼다. 이미 한 미션은 바꿀 수 없다.
  Future<void> _swap(int index) async {
    final plan = _plan;
    if (plan == null || index >= plan.slots.length) return;
    final slot = plan.slots[index];
    if (_doneToday(slot.missionId)) return;
    final today = dayOf(DateTime.now());
    var stats = await _missions.loadStats();
    final swapped = [...plan.swapped, slot.missionId];
    final group = slot.group ??
        switch (_missionOf(slot)?.category) {
          MissionCategory.daily => SlotGroup.daily,
          MissionCategory.growth => SlotGroup.growth,
          _ => SlotGroup.discoveryOrJournal,
        };
    var next = _recommender.pick(
      group: group,
      day: today,
      condition: plan.condition,
      records: _records,
      stats: stats,
      exclude: {for (final s in plan.slots) s.missionId, ...swapped},
      salt: group.index + swapped.length * 13,
    );
    // 갈래의 미션을 다 돌아봤으면 처음 뺀 것부터 다시 나온다.
    next ??= _recommender.pick(
      group: group,
      day: today,
      condition: plan.condition,
      records: _records,
      stats: stats,
      exclude: {for (final s in plan.slots) s.missionId},
      salt: group.index + swapped.length * 13,
    );
    if (next == null || !mounted) return;
    stats = stats.swapped(slot.missionId);
    await _missions.saveStats(stats);
    final slots = [...plan.slots];
    slots[index] = PlanSlot(missionId: next.id, group: group, source: slot.source);
    await _savePlan(plan.copyWith(slots: slots, swapped: swapped));
  }

  /// 목록에서 골라 오늘의 미션에 더한다 (5개까지).
  Future<void> _addMission({int tab = 0}) async {
    final plan = _plan;
    if (plan == null) return;
    if (plan.full) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('오늘의 미션은 $kMaxActiveMissions개까지예요. 하나를 빼고 더해 주세요')),
      );
      return;
    }
    final picked = await showMissionPicker(
      context,
      inPlan: {for (final s in plan.slots) s.missionId},
      custom: _prefs.customMissions,
      saveCustom: (list) async {
        await _space.saveCustomMissions(list);
        await _loadPrefs();
      },
      initialTab: tab,
    );
    if (!mounted) return;
    final current = _plan ?? plan;
    if (picked == null || current.contains(picked.id) || current.full) {
      await _ensurePlan();
      return;
    }
    await _savePlan(current.copyWith(slots: [...current.slots, PlanSlot(missionId: picked.id, source: SlotSource.added)]));
    await _ensurePlan();
  }

  Future<void> _removeSlot(int index) async {
    final plan = _plan;
    if (plan == null || index >= plan.slots.length) return;
    if (_doneToday(plan.slots[index].missionId)) return;
    await _savePlan(plan.copyWith(slots: [...plan.slots]..removeAt(index)));
  }

  Future<void> _setSlotLevel(String missionId, int level) async {
    final plan = _plan;
    if (plan == null) return;
    await _savePlan(plan.copyWith(slots: [
      for (final s in plan.slots) s.missionId == missionId ? s.copyWith(level: level) : s,
    ]));
  }

  /// 오늘 한 미션을 누르면 남긴 기록을 본다.
  Future<void> _showDone(Mission mission) async {
    final today = DateTime.now();
    final record = _records.firstWhere(
      (r) => r.missionId == mission.id && sameDay(r.completedAt, today),
      orElse: () => _records.first,
    );
    await showRecordDetail(context, record, asSheet: true);
  }

  Future<void> _openLetters() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LettersScreen(
          store: _space,
          onWrite: () => _openMission(missionById('letter')!),
        ),
      ),
    );
    await _loadPrefs();
  }

  /// 마지막으로 방 목록을 받은 계정. 토큰 갱신처럼 계정이 그대로인 알림에는 다시 받지 않는다.
  Object? _roomsAccount;

  Object? get _accountKey {
    final a = widget.account;
    return a == null || !a.signedIn ? null : (a.email, a.isGuest);
  }

  void _onAccountChanged() {
    if (mounted) setState(() {});
    final key = _accountKey;
    if (key == _roomsAccount) return;
    _roomsAccount = key;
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
      builder: (ctx) => const JdDialog(
        title: '어떻게 참여할까요?',
        message: '회원가입 없이 닉네임만으로 바로 참여할 수 있어요. '
            '게스트 기록은 이 브라우저에서만 이어서 볼 수 있어요.',
        actions: JdDialogButtons(
          cancelLabel: 'Google로 로그인',
          cancelResult: 'google',
          confirmLabel: '로그인 없이 참여',
          confirmResult: 'guest',
        ),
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
      // 게스트 계정은 만들어졌는데 뒤처리에서 오류가 난 경우에는 그대로 이어서 진행한다.
      if (widget.account!.signedIn) return true;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('바로 참여하지 못했어요. 잠시 후 다시 시도해 주세요')),
        );
      }
      return false;
    }
  }

  Future<void> _requestDeletion() async {
    final ok = await showJdConfirm(
      context,
      title: '계정 삭제를 요청할까요?',
      message: '참여 중인 방에서 바로 나가고, 내 인증 사진은 지금부터 아무도 볼 수 없어요. '
          '이미 쌓인 진행도는 방에 남아요. 사진·기록·계정은 7일 안에 실제로 삭제돼요.',
      confirmLabel: '삭제 요청',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    try {
      final due = await widget.account!.requestDeletion();
      if (!mounted) return;
      await showJdNotice(
        context,
        title: '삭제 요청을 접수했어요',
        message: '접수일: ${formatDateTime(DateTime.now())}\n처리 예정일: ${formatDateTime(due.toLocal())}까지',
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('삭제 요청을 보내지 못했어요. 다시 시도해 주세요')),
      );
    }
  }

  /// 챌린지 탭의 친구 줄과 챌린지 카드에 쓸 내 방들. 실패해도 홈은 그대로 쓴다.
  /// 이미 받는 중이면 새로 보내지 않고, 끝난 뒤 한 번 더 받는다.
  late final _loadRoom = SingleFlight(_fetchRooms);

  Future<void> _fetchRooms() async {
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
    // 참여 중인 방과 끝난 방, 방마다의 요약·참가자는 서로 기다릴 필요가 없어 한꺼번에 받는다.
    Future<void> joinedRooms() async {
      try {
        final ids = await rooms.myRoomIds();
        final joined = await Future.wait(ids.map((id) async {
          final membersF = rooms.members(id);
          // 방 상태를 알면 오늘 내 인증도 함께 받는다. 못 받으면 받아 둔 값을 쓰고, 없으면 모른다고 표시한다.
          final before = _joined.where((r) => r.id == id).firstOrNull;
          final known = before?.summary.status;
          Future<(List<MyCheckin>, bool)> mineOf() async {
            try {
              return (await rooms.myCheckins(id), true);
            } catch (_) {
              return before != null && before.mineLoaded ? (before.mine, true) : (const <MyCheckin>[], false);
            }
          }

          var mineF = known != null && known != RoomStatus.recruiting ? mineOf() : null;
          final (summary, members) = await (rooms.summary(id), membersF).wait;
          if (summary.status != RoomStatus.recruiting) mineF ??= mineOf();
          final (mine, ok) = summary.status != RoomStatus.recruiting ? await mineF! : (const <MyCheckin>[], true);
          return JoinedRoom(id, summary, members, mine: mine, mineLoaded: ok);
        }));
        if (mounted) setState(() => _joined = joined);
      } catch (_) {}
    }

    Future<void> finishedRooms() async {
      try {
        final ids = await rooms.finishedRoomIds();
        final finished = await Future.wait(ids.map((id) async => JoinedRoom(id, await rooms.summary(id), const [])));
        if (mounted) setState(() => _finished = finished);
      } catch (_) {}
    }

    await Future.wait([joinedRooms(), finishedRooms()]);
    _roomsLoadedAt = DateTime.now();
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
  Future<void> _newChallenge({bool join = false}) async {
    final wasSignedIn = widget.account?.signedIn ?? false;
    if (!await _readyForChallenge() || !mounted) return;
    final invite = widget.drafts?.invite;
    // 방금 로그인했는데 이미 참여 중인 방이 있으면, 초대받은 게 아닌 한 목록을 먼저 보여 준다.
    // 게스트로 막 들어온 경우는 참여 중인 방이 있을 수 없으므로 바로 만들기 화면으로 간다.
    final justGuest = !wasSignedIn && (widget.account?.isGuest ?? false);
    if (!wasSignedIn && !justGuest && invite == null && _joined.isNotEmpty) return;
    final roomId = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => RoomEntryScreen(
            rooms: widget.rooms!, inviteCode: invite, startJoin: join, buddyId: _prefs.buddy),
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
          builder: (_) => RoomScreen(
              rooms: widget.rooms!, roomId: roomId, cached: _joined.where((r) => r.id == roomId).firstOrNull)),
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
      // 저장된 기록이 그대로면(같은 목록) 다시 그릴 것이 없다.
      if (identical(records, _records) && !_loadFailed) return;
      setState(() {
        _records = records;
        _recordsLoaded = true;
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
      _prefsLoadedAt = DateTime.now();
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
    if (latest == null) {
      _framePixels = null;
      return;
    }
    // 사진을 풀어 액자 칸 색을 뽑는 일은 화면 밖에서 하고, 끝나면 액자에 건다.
    final id = latest.id;
    runHeavy(photoPixels, latest.photo!).then((pixels) {
      if (mounted && _framePhotoId == id) setState(() => _framePixels = pixels);
    });
  }

  Future<void> _openMission(Mission mission) async {
    final now = DateTime.now();
    final today = dayOf(now);
    final plan = _plan;
    PlanSlot? slot;
    for (final s in plan?.slots ?? const <PlanSlot>[]) {
      if (s.missionId == mission.id) slot = s;
    }
    final level = slot != null && plan != null ? plan.levelOf(slot) : (plan?.condition ?? Condition.normal).defaultLevel;
    final saved = await Navigator.of(context).push<MissionRecord>(
      MaterialPageRoute(
        builder: (_) => MissionScreen(
          mission: mission,
          repository: widget.repository,
          theme: mission.id == 'discovery' ? discoveryThemeFor(today, rerolled: _prefs.rerolled(today)) : null,
          dayColor: mission.id == 'today_color' ? dayColorFor(today) : null,
          level: level,
          records: _records,
          store: _missions,
          space: _space,
          pickPhoto: widget.pickPhoto,
          takePhoto: widget.takePhoto,
          onRerollTheme: _prefs.rerolled(today)
              ? null
              : () async {
                  await _reroll(today);
                  return discoveryThemeFor(today, rerolled: true);
                },
          onLevelChanged: slot == null ? null : (l) => _setSlotLevel(mission.id, l),
        ),
      ),
    );
    final before = countedRecords(_records);
    await _refreshCount();
    if (saved == null) {
      await _ensurePlan();
      return;
    }
    if (saved.counts) {
      try {
        await _missions.saveStats((await _missions.loadStats()).completed(mission.category));
      } catch (_) {}
    }
    // 편지함에서 쓴 편지처럼 오늘의 미션에 없던 미션은 목록에 더하지 않는다.
    await _loadPrefs();
    await _ensurePlan();
    final message = await _saveToAccount(saved.withoutPhoto());
    if (!mounted) return;

    final count = _loadFailed ? before + (saved.counts ? 1 : 0) : countedRecords(_records);
    final event = saved.counts ? spaceEventAt(count) : null;
    setState(() {
      _reaction = event != null && event.roomId == 'bedroom' && event.stage == kDecorMinStage['bedroom']
          ? buddyFirstMissionLine
          : buddyReaction(mission, withPhoto: saved.hasPhoto, seed: count);
      final changes = [
        if (event != null && !event.opensRoom) '${_prefs.decor.roomName(event.roomId)} · ${event.line}',
        if (saved.hasPhoto) '사진이 벽 액자에 걸렸어요',
        if (mission.proof == ProofType.letter) '편지를 봉인해 우편함에 넣었어요',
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
        duration: const Duration(seconds: 4),
        // 로그인 버튼이 붙어 있어도 몇 초 뒤엔 사라져야 아래 버튼을 가리지 않는다.
        persist: false,
        content: Text(saved.counts ? '+${saved.coins} 코인 · $message' : message),
        action: offerSignIn
            ? SnackBarAction(label: 'Google 로그인', onPressed: _signIn)
            : null,
      ),
    );
  }

  /// 새 방 문이 열리는 순간. 미리 알려 주지 않았으니 깜짝 선물처럼 보여 준다.
  Future<void> _showNewRoom(SpaceEvent event) {
    final name = _prefs.decor.roomName(event.roomId);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _InfoSheet(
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
        actions: const JdDialogButtons(cancelLabel: null, confirmLabel: '들어가 보기', confirmResult: null),
      ),
    );
  }

  /// 첫 미션으로 상자를 치우면 꾸미기가 열린다. 바로 꾸미러 갈 수 있게 묻는다.
  Future<void> _showDecorOpened(int count) async {
    final go = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _InfoSheet(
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
        actions: const JdDialogButtons(cancelLabel: '나중에', confirmLabel: '꾸미러 가기'),
      ),
    );
    if (go != true || !mounted) return;
    await _openDecor(_spaceState(), 'bedroom', isNightTime(DateTime.now()));
  }

  /// 잠긴 꾸미기를 눌렀을 때: 언제 열리는지 알려 주고, 상점은 미리 구경할 수 있게.
  Future<void> _showDecorLocked(SpaceState state, String roomId, bool night) async {
    final shop = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _InfoSheet(
        icon: Icon(Icons.lock_rounded, color: JdColors.wood, size: 32),
        title: const Text('아직 잠겨 있어요', textAlign: TextAlign.center),
        content: const Text(
          '오늘의 미션을 하나 해 보세요.\n상자가 치워지면 꾸미기가 열려요.\n\n상점은 지금도 구경하고 미리 사 둘 수 있어요.',
          textAlign: TextAlign.center,
        ),
        actions: const JdDialogButtons(cancelLabel: '닫기', confirmLabel: '상점 구경하기'),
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
              padding: EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: JdSheetTitle('같이 지낼 친구'),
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

  Future<void> _openLetter(FutureLetter letter) async {
    await showLetter(context, letter);
    await _space.saveLetters([
      for (final l in _prefs.letters) l.id == letter.id ? l.open() : l,
    ]);
    await _loadPrefs();
  }

  SpaceState _spaceState() => SpaceState.of(countedRecords(_records), coins: totalCoins(_records));

  /// 주간 날짜 칸을 누르면 그날이 골라진 기록 달력을 연다.
  void _openDay(DateTime day) {
    _recordsDay = day;
    _selectTab(_recordsTab);
  }

  /// 탭을 오갈 때 다시 받지 않아도 되는 시간.
  static const _tabFresh = Duration(seconds: 15);
  DateTime? _roomsLoadedAt;
  DateTime? _prefsLoadedAt;

  bool _fresh(DateTime? at, DateTime now) => at != null && now.difference(at) < _tabFresh;

  void _selectTab(int index) {
    if (index != _recordsTab) _recordsDay = null;
    // 탭을 오갈 때는 방금 받은 것이면 다시 묻지 않는다. 방에 다녀오거나 로그인하면 따로 새로 받는다.
    final now = DateTime.now();
    if (index == _challengeTab && !_fresh(_roomsLoadedAt, now)) _loadRoom();
    if (index == _homeTab) {
      // 기기 기록은 바뀌지 않았으면 다시 풀지 않고 다시 그리지도 않는다.
      _refreshCount();
      if (!_fresh(_prefsLoadedAt, now)) _loadPrefs();
      _ensurePlan();
    }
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
          countLetters: () async => (await _space.load()).letters.length,
          onOpenLetters: _openLetters,
          initialRecords: _recordsLoaded && !_loadFailed ? _records : null,
        ),
      _homeTab => _homeBody(context),
      _challengeTab => _challengeBody(context),
      _ => _MyPage(
          account: widget.account,
          onSignIn: _signIn,
          onDelete: _requestDeletion),
    };
    return Scaffold(
      body: SeaBackdrop(child: body),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: JdColors.edge))),
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: _selectTab,
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: '홈'),
            NavigationDestination(
                icon: Icon(Icons.people_outline_rounded), selectedIcon: Icon(Icons.people_rounded), label: '챌린지'),
            NavigationDestination(
                icon: Icon(Icons.calendar_today_outlined),
                selectedIcon: Icon(Icons.calendar_today_rounded),
                label: '기록'),
            NavigationDestination(
                icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: '내 정보'),
          ],
        ),
      ),
    );
  }

  Widget _homeBody(BuildContext context) {
    final now = DateTime.now();
    final today = dayOf(now);
    final byDay = recordsByDay(_records);
    final todayRecords = byDay[today] ?? const <MissionRecord>[];
    final away = _loadFailed ? 0 : daysAway(_records, today);
    final state = _spaceState();
    final shown = state.shownRoom(_prefs.pinnedRoom);
    final buddy = buddyById(_prefs.buddy);
    final theme = discoveryThemeFor(today, rerolled: _prefs.rerolled(today));
    final plan = _plan;
    if (plan != null && !plan.isFor(today)) {
      // 자정을 넘겨 화면이 그대로 열려 있으면 오늘의 미션을 새로 만든다.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensurePlan();
      });
    }
    final letters = _prefs.letters.where((l) => !l.opened && l.arrived(now)).toList();
    final night = isNightTime(now);

    return SafeArea(
      child: ListView(
        // 탭을 오가도 보던 자리를 기억한다.
        key: const PageStorageKey('homeList'),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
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
                    Text('저두잇',
                        style: TextStyle(
                            fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.6, height: 1.2, color: JdColors.ink)),
                  ],
                ),
              ),
              CoinCounter(coins: _prefs.decor.available(state.coins), textKey: const Key('coins')),
            ],
          ),
          const SizedBox(height: 12),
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
            line: _reaction ??
                buddyIdleLine(state, shown, doneToday: todayRecords.isNotEmpty, night: night, firstVisit: _firstVisit),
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
          const SizedBox(height: 18),
          _TodayMissions(
            plan: plan != null && plan.isFor(today) ? plan : null,
            missionOf: _missionOf,
            done: _doneToday,
            running: _running,
            theme: theme,
            dayColor: dayColorFor(today),
            onCondition: _setCondition,
            onOpen: (m) => _doneToday(m.id) ? _showDone(m) : _openMission(m),
            onSwap: _swap,
            onRemove: _removeSlot,
            onAdd: () => _addMission(),
          ),
          const SizedBox(height: 20),
          _WeekStrip(
            today: today,
            byDay: byDay,
            loadFailed: _loadFailed,
            recordCount: _records.length,
            onRetry: _refreshCount,
            onOpenRecords: () => _selectTab(_recordsTab),
            onOpenDay: _openDay,
          ),
          const SizedBox(height: 14),
          _ShortcutRow(
            onLetters: _openLetters,
            onMine: () => _addMission(tab: 5),
            waiting: _prefs.letters.where((l) => !l.arrived(now)).length,
            arrived: _prefs.letters.where((l) => l.arrived(now) && !l.opened).length,
          ),
        ],
      ),
    );
  }

  /// 챌린지 탭: 친구와 함께하는 것은 모두 여기에 모은다.
  /// 지난 챌린지 모두 보기 (기록 탭의 챌린지 기록과 같은 화면).
  Future<void> _openChallengeHistory() async {
    if (!_challengeAvailable || !widget.account!.signedIn) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ChallengeHistoryScreen(load: widget.rooms!.history, onOpen: _openRoom),
    ));
  }

  Widget _challengeBody(BuildContext context) {
    final available = _challengeAvailable;
    final now = DateTime.now();
    final full = _joined.length >= maxOpenRooms;
    final signedIn = available && widget.account!.signedIn;
    final shown = [for (final r in _joined) if (_challengeFilter.test(r, now)) r];
    final counts = {for (final f in ChallengeFilter.values) f: _joined.where((r) => f.test(r, now)).length};
    return SafeArea(
      child: ListView(
        key: const PageStorageKey('challengeList'),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          SizedBox(height: 48, child: Align(alignment: Alignment.centerLeft, child: Text('챌린지', key: const Key('challengeTitle'), style: jdTabTitle))),
          const SizedBox(height: 8),
          if (!available)
            const AppCard(
              padding: EdgeInsets.all(16),
              child: Text('지금은 서버에 연결하지 못해 친구 챌린지를 쓸 수 없어요.', style: TextStyle(fontSize: 13)),
            )
          else ...[
            TodayChallengeSummary(
              rooms: _joined,
              now: now,
              onTap: () => setState(() => _challengeFilter = ChallengeFilter.due),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('newChallenge'),
                    style: FilledButton.styleFrom(backgroundColor: JdColors.together),
                    onPressed: full ? null : _newChallenge,
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('챌린지 만들기'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('joinByCode'),
                    onPressed: full ? null : () => _newChallenge(join: true),
                    icon: const Icon(Icons.vpn_key_outlined, size: 18),
                    label: const Text('코드로 참가하기'),
                  ),
                ),
              ],
            ),
            if (full)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('챌린지는 한 번에 $maxOpenRooms개까지 함께할 수 있어요. 하나가 끝나면 새로 시작해 보세요.',
                    style: TextStyle(fontSize: 12, color: JdColors.subtle)),
              ),
            if (widget.drafts?.invite != null && !full) ...[
              const SizedBox(height: 12),
              AppCard(
                child: ListTile(
                  leading: Icon(Icons.mail_outline_rounded, color: JdColors.together),
                  title: const Text('초대받은 방이 있어요', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(signedIn ? '눌러서 참가해 보세요' : '로그인 없이 닉네임만으로 참가할 수 있어요'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _newChallenge,
                ),
              ),
            ],
            const SizedBox(height: 20),
            if (_joined.isNotEmpty) ...[
              ChallengeFilterBar(
                selected: _challengeFilter,
                counts: counts,
                onSelect: (f) => setState(() => _challengeFilter = f),
              ),
              const SizedBox(height: 10),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    switch (_challengeFilter) {
                      ChallengeFilter.due => '지금 인증할 챌린지가 없어요',
                      ChallengeFilter.done => '아직 오늘 인증한 챌린지가 없어요',
                      ChallengeFilter.waiting => '모집 중이거나 시작을 기다리는 챌린지가 없어요',
                      ChallengeFilter.all => '참여 중인 챌린지가 없어요',
                    },
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: JdColors.subtle),
                  ),
                ),
              for (final r in shown) ...[
                ChallengeRow(room: r, now: now, onTap: () => _openRoom(r.id)),
                const SizedBox(height: 8),
              ],
            ] else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text('혼자 하기 힘든 날엔 친구랑 같이 해 봐요.\n정리·책 읽기·운동 등 할 일과 기간을 정해 함께 인증해요.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: JdColors.subtle, height: 1.5)),
              ),
            if (signedIn)
              TextButton.icon(
                key: const Key('challengeHistory'),
                onPressed: _openChallengeHistory,
                icon: const Icon(Icons.history_rounded, size: 18),
                label: Text(_finished.isEmpty ? '끝난 챌린지는 기록에서 볼 수 있어요' : '끝난 챌린지 ${_finished.length}개 · 기록에서 보기'),
              ),
          ],
        ],
      ),
    );
  }
}

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// 며칠 쉬다 돌아왔을 때. 쉰 날을 탓하지 않고 반겨 준다.
/// 홈에서 쓰는 아래쪽 판: 그림·설명·버튼을 화면 아래에서 올려 보여 준다.
class _InfoSheet extends StatelessWidget {
  const _InfoSheet({required this.title, required this.content, required this.actions, this.icon});

  final Widget? icon;
  final Widget title;
  final Widget content;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[icon!, const SizedBox(height: 8)],
            DefaultTextStyle.merge(
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: JdColors.ink),
              child: title,
            ),
            const SizedBox(height: 12),
            DefaultTextStyle.merge(
              style: TextStyle(fontSize: 14, height: 1.45, color: JdColors.subtle),
              textAlign: TextAlign.center,
              child: content,
            ),
            const SizedBox(height: 22),
            actions,
          ],
        ),
      ),
    );
  }
}

class _WelcomeBack extends StatelessWidget {
  const _WelcomeBack({required this.daysAway, required this.buddy});

  final int daysAway;
  final Buddy buddy;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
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
                Text('그동안 채운 방은 그대로예요. 오늘은 쉬운 거 하나만 해 봐요.',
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
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: _BuddyBubble(buddy: buddy, line: line, change: change, onTap: onTapBuddy),
          ),
          if (!hiveView && !canDecorate(shownRoom, state.stageOf(shownRoom)))
            _DecorLockHint(done: state.missionCount, need: _decorUnlockCount(shownRoom)),
        ],
      ),
    );
  }
}

/// 이 방의 꾸미기가 열리는 누적 미션 수. 처음부터 열려 있으면 0.
int _decorUnlockCount(String roomId) {
  final min = kDecorMinStage[roomId] ?? 0;
  for (var i = 0; i < kSpaceTimeline.length; i++) {
    final e = kSpaceTimeline[i];
    if (e.roomId == roomId && e.stage >= min) return spaceThreshold(i);
  }
  return 0;
}

/// 꾸미기가 잠긴 동안 방 카드 아래에 보이는 진행도. 열리면 방 카드가 이 줄을 빼서 저절로 사라진다.
class _DecorLockHint extends StatelessWidget {
  const _DecorLockHint({required this.done, required this.need});

  final int done;
  final int need;

  @override
  Widget build(BuildContext context) {
    final n = need < 1 ? 1 : need;
    final d = done.clamp(0, n);
    const soft = Color(0xCCFFFFFF);
    return Padding(
      key: const Key('decorLockHint'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.lock_rounded, size: 13, color: soft),
              const SizedBox(width: 6),
              Expanded(
                child: Text('꾸미기까지 미션 $d/$n · ${n - d}개만 더 하면 열려요',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: soft)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // 각진 진행 막대. 움직이지 않고 지금 값만 보여 준다.
          Container(
            height: 8,
            decoration: BoxDecoration(
              color: const Color(0x26FFFFFF),
              border: Border.all(color: const Color(0x66FFFFFF)),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: d / n,
                heightFactor: 1,
                child: ColoredBox(color: JdColors.leaf),
              ),
            ),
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

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.today,
    required this.byDay,
    required this.loadFailed,
    required this.recordCount,
    required this.onRetry,
    required this.onOpenRecords,
    required this.onOpenDay,
  });

  final DateTime today;
  final Map<DateTime, List<MissionRecord>> byDay;
  final bool loadFailed;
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
          title: '이번 주',
          trailing: InkWell(
            onTap: loadFailed ? onRetry : onOpenRecords,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      loadFailed ? '기록을 불러오지 못했어요 · 다시' : '기록 $recordCount개 보기',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: JdColors.woodText),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 18, color: JdColors.woodText),
                ],
              ),
            ),
          ),
        ),
        AppCard(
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
        shape: CircleBorder(side: BorderSide(color: edge, width: today ? 2 : 1)),
      ),
      child: !done
          ? null
          : full
              ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
              : Text('$count',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: count >= 2 ? Colors.white : JdColors.woodText)),
    );
  }
}

/// 미션 줄을 묶는 판. 줄 사이에 얇은 선을 넣는다.
class _MissionPanel extends StatelessWidget {
  const _MissionPanel({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 66, endIndent: 16, color: JdColors.seam),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _MissionRow extends StatelessWidget {
  const _MissionRow({
    super.key,
    required this.mission,
    required this.level,
    required this.completed,
    required this.onTap,
    this.running = false,
    this.subtitle,
    this.swatch,
    this.tag,
    this.trailing,
  });

  final Mission mission;
  final int level;
  final bool completed;
  final bool running;
  final VoidCallback onTap;

  /// 제목 아래 한 줄 (예: 오늘의 발견 주제).
  final String? subtitle;

  /// 오늘의 색깔 칸.
  final Color? swatch;

  /// '내 미션', '더한 미션' 같은 작은 표시.
  final String? tag;

  /// 오른쪽 끝 버튼 (바꾸기, 빼기).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final m = mission;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              MissionIcon(mission: m, done: completed, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: completed ? FontWeight.w400 : FontWeight.w600,
                            color: completed ? JdColors.faint : JdColors.ink,
                            decoration: completed ? TextDecoration.lineThrough : null,
                            decorationColor: JdColors.seamDark)),
                    if (completed)
                      Text('오늘 완료했어요 · 눌러서 기록 보기', style: TextStyle(fontSize: 12, color: JdColors.faint))
                    else ...[
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(
                            children: [
                              if (swatch != null) ...[
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: ShapeDecoration(
                                    color: swatch,
                                    shape: CircleBorder(side: BorderSide(color: JdColors.edgeStrong)),
                                  ),
                                ),
                                const SizedBox(width: 5),
                              ],
                              Flexible(
                                child: Text(subtitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12, color: JdColors.woodText, fontWeight: FontWeight.w600)),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 3),
                      // 한 줄에 둔다. 설명이 길면 설명만 줄이고 코인은 항상 같은 줄 끝에 보인다.
                      Row(
                        children: [
                          CategoryBadge(category: m.category, special: m.special, small: true),
                          const SizedBox(width: 6),
                          if (running) ...[
                            Text('진행 중',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: JdColors.leafDeep)),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              [if (tag != null) tag!, missionMetaLine(m, level)].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: JdColors.faint),
                            ),
                          ),
                          const SizedBox(width: 6),
                          RewardTag(coins: m.rewardAt(level)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) trailing! else const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// 홈 맨 아래 바로가기 두 칸: 편지함, 내 미션. 가로로 나란히 둬서 세로 길이를 줄인다.
class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({required this.onLetters, required this.onMine, required this.waiting, required this.arrived});
  final VoidCallback onLetters;
  final VoidCallback onMine;
  final int waiting;
  final int arrived;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _ShortcutCard(
              onTap: onLetters,
              icon: PixelGlyph(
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
              title: '편지함',
              note: arrived > 0
                  ? '새 편지 $arrived통'
                  : waiting > 0
                      ? '기다리는 편지 $waiting통'
                      : '미래의 나에게',
              highlight: arrived > 0,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _ShortcutCard(
              key: const Key('myMissions'),
              onTap: onMine,
              icon: Icon(Icons.star_rounded, size: 20, color: JdColors.wood),
              title: '내 미션',
              note: '만들고 관리하기',
            ),
          ),
        ],
      ),
    );
  }
}

class _ShortcutCard extends StatelessWidget {
  const _ShortcutCard(
      {super.key, required this.onTap, required this.icon, required this.title, required this.note, this.highlight = false});
  final VoidCallback onTap;
  final Widget icon;
  final String title;
  final String note;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              SizedBox(width: 22, child: Center(child: icon)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: JdColors.ink)),
                    Text(note,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: highlight ? JdColors.woodText : JdColors.faint)),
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

/// 오늘의 미션 판. 안 한 미션을 먼저 3개까지 보여 주고, 나머지는 '전체 보기' 판에서 본다.
/// 끝낸 미션은 한 줄로 접어 둔다. 컨디션은 제목 옆 버튼을 눌러 아래 판에서 고른다.
class _TodayMissions extends StatefulWidget {
  const _TodayMissions({
    required this.plan,
    required this.missionOf,
    required this.done,
    required this.running,
    required this.theme,
    required this.dayColor,
    required this.onCondition,
    required this.onOpen,
    required this.onSwap,
    required this.onRemove,
    required this.onAdd,
  });

  final DailyPlan? plan;
  final Mission? Function(PlanSlot) missionOf;
  final bool Function(String missionId) done;
  final Set<String> running;
  final DiscoveryTheme theme;
  final DayColor dayColor;
  final ValueChanged<Condition?> onCondition;
  final ValueChanged<Mission> onOpen;
  final ValueChanged<int> onSwap;
  final ValueChanged<int> onRemove;
  final VoidCallback onAdd;

  @override
  State<_TodayMissions> createState() => _TodayMissionsState();
}

class _TodayMissionsState extends State<_TodayMissions> {
  /// 홈에 바로 보이는 안 한 미션 수.
  static const _shownTodo = 3;

  bool _doneOpen = false;

  Widget _row(DailyPlan plan, int i, PlanSlot slot, Mission m, {VoidCallback? after}) {
    final w = widget;
    final completed = w.done(m.id);
    void act(VoidCallback f) {
      after?.call();
      f();
    }

    return _MissionRow(
      key: ValueKey('plan-${m.id}'),
      mission: m,
      level: plan.levelOf(slot),
      completed: completed,
      running: w.running.contains(m.id),
      subtitle: m.id == 'discovery'
          ? '주제: ${w.theme.title}'
          : m.id == 'today_color'
              ? '오늘의 색: ${w.dayColor.name}'
              : null,
      swatch: m.id == 'today_color' ? w.dayColor.color : null,
      tag: slot.source == SlotSource.recommended ? null : (slot.source == SlotSource.mine ? '내 미션' : '더한 미션'),
      onTap: () => act(() => w.onOpen(m)),
      trailing: completed
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: 4, right: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilledButton(
                    key: ValueKey('start-${m.id}'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(56, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    onPressed: () => act(() => w.onOpen(m)),
                    child: Text(w.running.contains(m.id) ? '이어하기' : '시작'),
                  ),
                  // 바꾸기·빼기는 시작 버튼 아래에 작고 흐리게 둔다.
                  slot.source == SlotSource.recommended
                      ? IconButton(
                          key: ValueKey('swap-${m.id}'),
                          tooltip: '다른 미션으로 바꾸기',
                          icon: const Icon(Icons.shuffle_rounded, size: 16),
                          color: JdColors.faint,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 44, height: 28),
                          onPressed: () => act(() => w.onSwap(i)),
                        )
                      : IconButton(
                          key: ValueKey('remove-${m.id}'),
                          tooltip: '오늘 목록에서 빼기',
                          icon: const Icon(Icons.close, size: 16),
                          color: JdColors.faint,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 44, height: 28),
                          onPressed: () => act(() => w.onRemove(i)),
                        ),
                ],
              ),
            ),
    );
  }

  /// 오늘 미션 전체를 아래 판에서 본다. 고르면 판을 닫고 그 동작을 한다.
  Future<void> _openAll(DailyPlan plan, List<(int, PlanSlot, Mission)> rows) {
    final ordered = [
      ...rows.where((r) => !widget.done(r.$3.id)),
      ...rows.where((r) => widget.done(r.$3.id)),
    ];
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(title: '오늘의 미션 전체', note: '${rows.length}개'),
                _MissionPanel(children: [
                  for (final (i, slot, m) in ordered) _row(plan, i, slot, m, after: () => Navigator.of(ctx).pop()),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickCondition(DailyPlan plan) {
    return showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('오늘의 기분', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: JdColors.ink)),
              const SizedBox(height: 4),
              Text('고르면 기분에 맞는 미션을 추천해요',
                  style: TextStyle(fontSize: 13, color: JdColors.subtle)),
              const SizedBox(height: 14),
              _ConditionPicker(
                selected: plan.condition,
                onChanged: (c) {
                  Navigator.of(ctx).pop();
                  widget.onCondition(c);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    if (plan == null) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(title: '오늘의 미션', note: '하나만 해도 충분해요'),
          Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        ],
      );
    }
    final rows = <(int, PlanSlot, Mission)>[
      for (var i = 0; i < plan.slots.length; i++)
        if (widget.missionOf(plan.slots[i]) case final m?) (i, plan.slots[i], m),
    ];
    final todo = rows.where((r) => !widget.done(r.$3.id)).toList();
    final finished = rows.where((r) => widget.done(r.$3.id)).toList();
    final hidden = todo.length - _shownTodo;
    final c = plan.condition;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          title: '오늘의 미션',
          note: '하나만 해도 충분해요',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                key: const Key('conditionButton'),
                customBorder: JdShapes.chip,
                onTap: () => _pickCondition(plan),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: ShapeDecoration(
                    color: c == null ? JdColors.cream : JdColors.soloTint,
                    shape: c == null ? JdShapes.chip : JdShapes.chipOn,
                  ),
                  child: Text(c == null ? '오늘의 기분' : '${c.emoji} ${c.label}',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: c == null ? JdColors.subtle : JdColors.soloText)),
                ),
              ),
              const SizedBox(width: 10),
              Text('${finished.length}/${rows.length}',
                  key: const Key('planProgress'),
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: JdColors.subtle)),
            ],
          ),
        ),
        _MissionPanel(children: [
          if (todo.isEmpty && rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Text('오늘 미션을 다 했어요!',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: JdColors.leafDeep)),
            ),
          for (final (i, slot, m) in todo.take(_shownTodo)) _row(plan, i, slot, m),
          if (finished.isNotEmpty) ...[
            InkWell(
              key: const Key('doneToggle'),
              onTap: () => setState(() => _doneOpen = !_doneOpen),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
                child: Row(
                  children: [
                    Icon(Icons.check_circle_rounded, size: 18, color: JdColors.leaf),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('완료한 미션 ${finished.length}개',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: JdColors.subtle)),
                    ),
                    Icon(_doneOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                        size: 20, color: JdColors.faint),
                  ],
                ),
              ),
            ),
            if (_doneOpen)
              for (final (i, slot, m) in finished) _row(plan, i, slot, m),
          ],
        ]),
        const SizedBox(height: 4),
        Row(
          children: [
            if (!plan.full)
              TextButton.icon(
                onPressed: widget.onAdd,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('미션 추가하기'),
              ),
            const Spacer(),
            if (hidden > 0)
              TextButton(
                key: const Key('allMissions'),
                onPressed: () => _openAll(plan, rows),
                child: Text('전체 보기 +$hidden'),
              ),
          ],
        ),
      ],
    );
  }
}

/// 오늘의 컨디션. 고르지 않아도 되고, 다시 누르면 풀린다.
class _ConditionPicker extends StatelessWidget {
  const _ConditionPicker({required this.selected, required this.onChanged});
  final Condition? selected;
  final ValueChanged<Condition?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (final c in Condition.values) ...[
              if (c.index > 0) const SizedBox(width: 6),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: selected == c,
                  child: InkWell(
                    key: ValueKey('condition-${c.name}'),
                    customBorder: JdShapes.chip,
                    onTap: () => onChanged(selected == c ? null : c),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                      decoration: ShapeDecoration(
                        color: selected == c ? JdColors.soloTint : JdColors.cream,
                        shape: selected == c ? JdShapes.chipOn : JdShapes.chip,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('${c.emoji} ${c.label}',
                            maxLines: 1,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: selected == c ? JdColors.soloText : JdColors.subtle)),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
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
      appBar: AppBar(
          toolbarHeight: 64,
          titleTextStyle: jdTabTitle,
          title: const Text('내 정보'),
          backgroundColor: JdColors.ocean ? Colors.transparent : null),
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
        Text('테마', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: JdColors.ink)),
        const SizedBox(height: 4),
        Text('고르면 바로 바뀌고, 이 기기에 저장돼요.', style: TextStyle(fontSize: 13, color: JdColors.subtle)),
        const SizedBox(height: 12),
        Row(
          children: [
            for (final skin in JdSkin.values) ...[
              if (skin != JdSkin.values.first) const SizedBox(width: 12),
              Expanded(
                child: JdSkin.choosable.contains(skin)
                    ? _SkinOption(skin: skin, selected: skin == current, onTap: () => onPick(skin))
                    // 아직 만드는 중인 스킨: 자물쇠를 달고, 누르면 개발 중이라고 알려 준다.
                    : _SkinOption(
                        skin: skin,
                        selected: false,
                        locked: true,
                        onTap: () => ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(SnackBar(content: Text('${skin.label} 테마는 개발 중이에요'))),
                      ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _SkinOption extends StatelessWidget {
  const _SkinOption({required this.skin, required this.selected, required this.onTap, this.locked = false});

  final JdSkin skin;
  final bool selected;
  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = skin == JdSkin.ocean ? JdPalette.oceanSkin : JdPalette.woodSkin;
    final shape = JdShapes.round(
        16, BorderSide(color: selected ? JdColors.woodText : JdColors.edge, width: selected ? 2 : 1));
    return Semantics(
      selected: selected,
      button: true,
      label: locked ? '${skin.label} 테마, 개발 중' : '${skin.label} 테마',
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
                // 그 스킨의 바탕·판·버튼을 작게 보여 준다. 잠긴 스킨은 흐리게.
                Opacity(
                  opacity: locked ? 0.45 : 1,
                  child: Container(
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
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.edge),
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
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ),
                    ],
                  ),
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
                    if (locked) Icon(Icons.lock_rounded, key: const Key('skinLocked'), size: 16, color: JdColors.faint),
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

Future<bool> _confirmGuestSignOut(BuildContext context) => showJdConfirm(
      context,
      title: '게스트에서 로그아웃할까요?',
      message: '로그아웃하면 이 게스트 계정으로 다시 들어올 수 없어요. 참여 중인 방도 다시 볼 수 없어요.',
      confirmLabel: '로그아웃',
      destructive: true,
    );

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
                          ? '게스트로 참여 중이에요.\n이 브라우저에서만 이어서 쓸 수 있어요.'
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
