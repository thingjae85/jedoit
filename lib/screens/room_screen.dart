import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../models/room.dart';
import '../models/room_compare.dart';
import '../services/chat_service.dart';
import '../services/profile_photos.dart';
import '../services/room_service.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/on_screen.dart';
import '../utils/single_flight.dart';
import '../widgets/challenge_list.dart';
import '../widgets/jd_widgets.dart';
import '../widgets/pixel_ui.dart';
import '../widgets/place_setup.dart';
import '../widgets/profile_photo.dart';
import '../widgets/room_feed.dart';
import '../widgets/skin.dart';
import '../widgets/jd_dialog.dart';
import 'chat_screen.dart';
import 'checkin_screen.dart';
import 'room_entry_screen.dart';

/// 초대 링크: 앱 주소에 `?invite=코드`를 붙인다. OAuth의 `code` 파라미터와 겹치지 않는다.
String inviteLink(Uri base, String code) => Uri(
      scheme: base.scheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: base.path,
      queryParameters: {'invite': code},
    ).toString();

/// 방 상태를 한 줄 제목으로. 홈의 챌린지 카드에서도 쓴다.
String roomStatusTitle(RoomStatus status) => switch (status) {
      RoomStatus.recruiting => '친구를 기다리고 있어요',
      RoomStatus.scheduled => '시작을 기다리고 있어요',
      RoomStatus.active => '함께 하는 중',
      RoomStatus.finished => '챌린지가 끝났어요',
      RoomStatus.cancelled => '취소된 방이에요',
      RoomStatus.expired => '모집 시간이 끝났어요',
    };

/// 방 화면: 모집(초대 QR) → 예약 → 기간(3·5·7일) 동안 인증 → 종료 결과.
class RoomScreen extends StatefulWidget {
  const RoomScreen({
    super.key,
    required this.rooms,
    required this.roomId,
    this.now = DateTime.now,
    this.autoRefresh = const Duration(seconds: 5),
    this.chat,
    this.cached,
  });

  final RoomService rooms;

  /// 챌린지 목록에서 이미 받아 둔 이 방 정보. 있으면 서버 답을 기다리지 않고 바로 보여 주고,
  /// 그동안 최신 정보를 받아 바꿔 넣는다.
  final JoinedRoom? cached;

  /// 단톡방. 비워 두면 단톡방을 열 때 Supabase로 만든다.
  final ChatService? chat;
  final String roomId;
  final DateTime Function() now;

  /// 방 화면을 보는 동안 피드를 다시 불러오는 간격. null이면 끈다.
  final Duration? autoRefresh;

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  RoomSummary? _summary;
  List<RoomMember> _members = [];
  List<MyCheckin> _mine = [];
  List<FeedItem> _feed = [];
  RoomRound _round = const RoomRound();
  bool _loadFailed = false;
  bool _busy = false;
  Timer? _timer;
  bool _refreshing = false;

  /// 피드·내 인증을 한 번이라도 받았는지. 받기 전에는 "아직 인증이 없어요" 대신 불러오는 중을 보여 준다.
  bool _feedLoaded = false;
  bool _mineLoaded = false;

  /// 실시간 연결(새 인증·메시지)이 살아 있는지. 살아 있으면 5초마다는 가볍게(방 요약·참가자·피드만) 확인하고,
  /// 나머지는 실시간 소식이 오거나 [kLiveSafetyEvery]번에 한 번 확인한다.
  bool _live = false;
  int _tick = 0;
  void Function()? _unlisten;

  /// 안 보이는 동안 건너뛴 확인이 있으면 다시 보일 때 바로 한 번 확인한다.
  bool _missed = false;

  /// 단톡방에서 아직 안 읽은 친구 메시지 수. 이 기기에서 마지막으로 본 메시지 번호 뒤부터 센다.
  int _unread = 0;
  int? _seenChatId;

  late final ChatService _chat = widget.chat ?? SupabaseChatService();
  String get _seenKey => 'jeoduit.chatSeen.${widget.roomId}';

  /// 방 정보 요청은 한 번에 하나만 돈다. 도는 중에 또 부르면 끝난 뒤 한 번만 더 받고,
  /// 그중 하나라도 전체를 원했으면 전체를 받는다. 그래서 늦게 온 오래된 응답이 새 값을 덮지 않는다.
  Future<void>? _loading;
  bool _queued = false;
  bool _queuedFull = false;

  /// 내가 화면에서 먼저 바꾼 피드(응원 누르기)의 횟수. 요청 도중 바뀌면 그 응답의 피드는 버리고 다시 받는다.
  int _localEdits = 0;

  /// 내 인증 내역·피드를 못 받아 왔는지. 못 받았으면 '오늘 인증하기'나 빈 피드로 잘못 보이지 않게 한다.
  bool _mineFailed = false;
  bool _feedFailed = false;
  late final _countUnread = SingleFlight(_loadUnread);

  @override
  void initState() {
    super.initState();
    final cached = widget.cached;
    if (cached != null) {
      _summary = cached.summary;
      _members = cached.members;
      _mine = cached.mine;
      // 목록은 모집 중이 아닐 때만 내 인증을 받아 둔다.
      _mineLoaded = cached.mineLoaded && cached.summary.status != RoomStatus.recruiting;
    }
    WidgetsBinding.instance.addObserver(this);
    _load().then((_) => _checkUnread());
    try {
      _unlisten = _chat.listen(widget.roomId, _checkUnread,
          onCheckin: () => _autoRefresh(full: true), onStatus: (live) => _live = live);
    } catch (_) {
      // 실시간 연결이 안 되면 주기 확인만으로 받는다.
    }
    final every = widget.autoRefresh;
    if (every != null) _timer = Timer.periodic(every, (_) => _poll());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _unlisten?.call();
    _tabs.dispose();
    super.dispose();
  }

  /// 방 정보 전체를 다시 받는다. 이미 받는 중이면 새로 보내지 않고, 끝난 뒤 한 번 더 받는다.
  Future<void> _load() => _requestLoad(full: true);

  Future<void> _requestLoad({required bool full}) {
    final running = _loading;
    if (running != null) {
      _queued = true;
      _queuedFull |= full;
      return running;
    }
    return _loading = _loadLoop(full);
  }

  Future<void> _loadLoop(bool full) async {
    try {
      var next = full;
      while (true) {
        await _fetch(full: next);
        if (!_queued || !mounted) break;
        next = _queuedFull;
        _queued = false;
        _queuedFull = false;
      }
    } finally {
      _loading = null;
    }
  }

  void _poll() {
    if (!mounted) return;
    if (!isOnScreen(context)) {
      _missed = true;
      return;
    }
    _tick++;
    _autoRefresh(full: !_live || _tick % kLiveSafetyEvery == 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _catchUp();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _catchUp();
  }

  void _catchUp() {
    if (!_missed || !mounted || !isOnScreen(context)) return;
    _missed = false;
    _autoRefresh(full: true);
  }

  /// 친구가 들어오거나 인증하면 새로고침 없이 화면에 나타나고, 알림을 띄운다.
  /// 단톡방의 안 읽은 메시지 수도 이때 다시 센다.
  Future<void> _autoRefresh({bool full = true}) async {
    final s = _summary;
    // 피드를 처음 받기 전에는 비교할 것이 없어 알림을 띄우지 않는다.
    if (_busy || s == null || !_feedLoaded) return;
    if (_refreshing) {
      // 도는 중에 온 소식은 버리지 않고 한 번 더 받도록 줄 세운다(여러 번 와도 한 번으로 모인다).
      unawaited(_requestLoad(full: full));
      return;
    }
    final status = s.statusAt(widget.now());
    if (status != RoomStatus.active && status != RoomStatus.recruiting && status != RoomStatus.scheduled) return;
    _refreshing = true;
    try {
      final beforeFeed = {for (final f in _feed) f.key};
      final beforeMembers = {for (final m in _members) m.displayName};
      await _requestLoad(full: full);
      if (!mounted) return;
      final joined = _members.where((m) => !m.isMe && !beforeMembers.contains(m.displayName)).toList();
      final fresh = _feed.where((f) => !f.isMe && !beforeFeed.contains(f.key)).toList();
      final message = joined.isNotEmpty
          ? '${joined.first.displayName}님이 방에 들어왔어요! 👋'
          : fresh.isNotEmpty
              ? '${fresh.first.displayName}님이 방금 인증했어요! 응원해 주세요 👏'
              : null;
      if (message != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
      // 실시간으로 새 메시지 소식을 받는 동안은 그때 센다.
      if (full) await _checkUnread();
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _checkUnread() => _countUnread();

  /// 마지막으로 본 뒤 친구가 보낸 메시지 수를 센다. 못 세면 그대로 둔다.
  Future<void> _loadUnread() async {
    if (!_chatOpen(_summary) || _tabs.index == _chatTab) return;
    try {
      if (_seenChatId == null) {
        try {
          _seenChatId = (await SharedPreferences.getInstance()).getInt(_seenKey) ?? 0;
        } catch (_) {
          _seenChatId = 0;
        }
      }
      final fresh = await _chat.messages(widget.roomId, after: _seenChatId!);
      final n = fresh.where((m) => !m.isMe).length;
      if (mounted && n != _unread) setState(() => _unread = n);
    } catch (_) {}
  }

  /// 단톡방을 보고 나오면 지금까지 온 메시지를 읽은 것으로 한다.
  Future<void> _markChatSeen() async {
    try {
      final fresh = await _chat.messages(widget.roomId, after: _seenChatId ?? 0);
      if (fresh.isNotEmpty) {
        _seenChatId = fresh.map((m) => m.id).reduce((a, b) => a > b ? a : b);
        try {
          await (await SharedPreferences.getInstance()).setInt(_seenKey, _seenChatId!);
        } catch (_) {}
      }
    } catch (_) {}
    if (mounted) setState(() => _unread = 0);
  }

  Future<void> _react(FeedItem item, Reaction r) async {
    if (!_feed.any((f) => f.key == item.key)) return;
    // 피드는 고치지 않고 새 목록으로 바꿔 넣는다(바뀐 카드만 다시 그리도록).
    void put(FeedItem next) {
      final j = _feed.indexWhere((f) => f.key == item.key);
      if (!mounted || j < 0) return;
      _localEdits++;
      setState(() => _feed = [..._feed]..[j] = next);
    }

    put(item.withReaction(r, !item.mine(r)));
    try {
      put(item.withReaction(r, await widget.rooms.toggleReaction(widget.roomId, item, r)));
    } catch (e) {
      if (!mounted) return;
      put(item);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(roomErrorMessage(e))));
    }
  }

  int _avatarIndexOf(FeedItem item) =>
      _members.indexWhere((m) => m.nickname == item.nickname && m.nicknameNo == item.nicknameNo).clamp(0, 99);

  /// 오늘(한국 시간) 인증만
  List<FeedItem> _todayFeed() {
    final k = widget.now().toUtc().add(const Duration(hours: 9));
    return _feed.where((f) => f.date.year == k.year && f.date.month == k.month && f.date.day == k.day).toList();
  }

  /// 방장이 정한 인증 장소
  RoomPlace? _place;

  /// 친구가 나를 태그한 같이 했어요 (수락·거절 대기)
  List<TogetherInvite> _invites = [];

  Future<void> _answer(TogetherInvite invite, bool accept) => _run(() async {
        await widget.rooms.answerTogether(widget.roomId, invite, accept: accept);
        await _load();
      }, done: accept ? '같이 했어요를 수락했어요. 내 인증도 올라갔어요' : '같이 했어요를 거절했어요');

  Future<void> _editPlace() async {
    final place = await editRoomPlace(context, widget.rooms, widget.roomId, _place);
    if (mounted) setState(() => _place = place);
  }

  /// 서버에서 방 정보를 받는다. 서로 기다릴 필요가 없는 요청은 한꺼번에 보내고(서버가 멀어
  /// 하나씩 보내면 그만큼 늦어진다), 방 요약·참가자가 오면 먼저 보여 준 뒤 나머지를 채운다.
  /// [full]이 false면 자주 바뀌는 방 요약·참가자·피드만 받는다.
  /// 받은 값이 화면에 있는 것과 같으면 다시 그리지 않고, 바뀐 것만 바꿔 넣는다.
  Future<void> _fetch({required bool full}) async {
    // 실패하면 (null, false). 실패한 칸은 이전 값을 그대로 둔다.
    Future<(T?, bool)> attempt<T>(Future<T> Function() load) async {
      try {
        return (await load(), true);
      } catch (_) {
        return (null, false);
      }
    }

    bool needsChecks(RoomStatus s) => s != RoomStatus.recruiting;
    bool needsInvites(RoomStatus s) => s == RoomStatus.active || s == RoomStatus.scheduled;
    final id = widget.roomId;
    final edits = _localEdits;
    final known = _summary?.status;
    final summaryF = widget.rooms.summary(id);
    final membersF = widget.rooms.members(id);
    final roundF = full ? attempt(() => widget.rooms.round(id)) : null;
    final placeF = full ? attempt(() => widget.rooms.place(id)) : null;
    // 방 상태를 이미 알면 피드·내 인증도 기다리지 않고 함께 보낸다.
    var feedF = known != null && needsChecks(known) ? attempt(() => widget.rooms.feed(id)) : null;
    var mineF = full && known != null && needsChecks(known) ? attempt(() => widget.rooms.myCheckins(id)) : null;
    var invitesF =
        full && known != null && needsInvites(known) ? attempt(() => widget.rooms.togetherInvites(id)) : null;

    final RoomSummary s;
    final List<RoomMember> m;
    try {
      (s, m) = await (summaryF, membersF).wait;
    } catch (_) {
      if (mounted && _summary == null) setState(() => _loadFailed = true);
      return;
    }
    final checks = needsChecks(s.status);
    if (checks) {
      feedF ??= attempt(() => widget.rooms.feed(id));
      if (full) mineF ??= attempt(() => widget.rooms.myCheckins(id));
    }
    if (full && needsInvites(s.status)) invitesF ??= attempt(() => widget.rooms.togetherInvites(id));
    // 새로 들어온 친구나 바뀐 사진이 있으면 프로필 사진도 다시 불러온다.
    ProfilePhotos.instance?.ensure(id);
    if (!mounted) return;
    if (_summary == null) {
      // 방을 처음 여는 중이면 요약과 참가자부터 보여 준다.
      setState(() {
        _summary = s;
        _members = m;
        _loadFailed = false;
      });
    }
    final feed = checks ? await feedF! : (<FeedItem>[], true);
    final mine = !full ? null : (checks ? await mineF! : (<MyCheckin>[], true));
    final round = roundF == null ? null : await roundF;
    final place = placeF == null ? null : await placeF;
    final invites = !full ? null : (needsInvites(s.status) ? await invitesF! : (<TogetherInvite>[], true));
    if (!mounted) return;

    // 요청하는 사이 내가 응원을 눌렀으면 이 피드는 그 전 값이라 버리고 다시 받는다.
    final feedStale = edits != _localEdits;
    if (feedStale) {
      _queued = true;
    }

    final nextSummary = sameSummary(_summary, s) ? _summary! : s;
    final nextMembers = sameList(_members, m, sameMember) ? _members : m;
    var nextFeed = _feed;
    var feedLoaded = _feedLoaded, feedFailed = _feedFailed;
    if (!feedStale) {
      if (feed.$2) {
        final merged = mergeFeed(_feed, feed.$1!);
        if (!sameList(_feed, merged, (a, b) => identical(a, b))) nextFeed = merged;
        feedLoaded = true;
        feedFailed = false;
      } else {
        feedFailed = !_feedLoaded;
      }
    }
    var nextMine = _mine;
    var mineLoaded = _mineLoaded, mineFailed = _mineFailed;
    if (mine != null) {
      if (mine.$2) {
        if (!sameList(_mine, mine.$1!, sameMine)) nextMine = mine.$1!;
        mineLoaded = true;
        mineFailed = false;
      } else {
        // 못 받았으면 받아 둔 값을 그대로 두고, 한 번도 못 받았으면 실패로 표시한다.
        mineFailed = !_mineLoaded;
      }
    }
    final nextRound = round != null && round.$2 && !sameRound(_round, round.$1!) ? round.$1! : _round;
    final nextPlace = place != null && place.$2 && !samePlace(_place, place.$1) ? place.$1 : _place;
    final nextInvites =
        invites != null && invites.$2 && !sameList(_invites, invites.$1!, sameInvite) ? invites.$1! : _invites;

    final changed = !identical(nextSummary, _summary) ||
        !identical(nextMembers, _members) ||
        !identical(nextFeed, _feed) ||
        !identical(nextMine, _mine) ||
        !identical(nextRound, _round) ||
        !identical(nextPlace, _place) ||
        !identical(nextInvites, _invites) ||
        feedLoaded != _feedLoaded ||
        feedFailed != _feedFailed ||
        mineLoaded != _mineLoaded ||
        mineFailed != _mineFailed ||
        _loadFailed;
    if (!changed) return;
    setState(() {
      _summary = nextSummary;
      _members = nextMembers;
      _feed = nextFeed;
      _mine = nextMine;
      _round = nextRound;
      _place = nextPlace;
      _invites = nextInvites;
      _feedLoaded = feedLoaded;
      _feedFailed = feedFailed;
      _mineLoaded = mineLoaded;
      _mineFailed = mineFailed;
      _loadFailed = false;
    });
  }

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (done != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(roomErrorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmStart() async {
    final late = suggestTomorrow(widget.now());
    final days = _summary?.days ?? 3;
    final tomorrow = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        var pick = late;
        return StatefulBuilder(
          builder: (ctx, setPick) {
            Widget option(bool t) => _StartOption(
                  key: Key(t ? 'startTomorrow' : 'startToday'),
                  title: t ? '내일부터' : '오늘부터',
                  note: t ? '내일 0시에 시작해요' : '오늘이 1일차예요',
                  recommended: t == late,
                  selected: pick == t,
                  onTap: () => setPick(() => pick = t),
                );
            return JdDialog(
              title: '언제부터 시작할까요?',
              message: '${_members.length == 1 ? '혼자서' : '지금 참가한 ${_members.length}명이'} $days일 동안 진행해요. 확정 후에는 새로 참가할 수 없어요.'
                  '${late ? ' 저녁이라 내일부터를 추천해요.' : ''}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [option(false), const SizedBox(height: 8), option(true)],
              ),
              actions: JdDialogButtons(
                confirmLabel: '시작 확정',
                confirmKey: const Key('startConfirm'),
                cancelResult: null,
                onConfirm: () => Navigator.of(ctx).pop(pick),
              ),
            );
          },
        );
      },
    );
    if (tomorrow != null) {
      await _run(() => widget.rooms.confirmStart(widget.roomId, tomorrow: tomorrow),
          done: tomorrow ? '확정했어요! 내일 0시에 시작해요' : '시작했어요! 오늘 첫 인증을 올려 보세요');
    }
    await _load();
  }

  Future<void> _leave() async {
    final active = _summary?.statusAt(widget.now()) == RoomStatus.active;
    final ok = await _ask(
      '방에서 나갈까요?',
      active
          ? '지금까지 쌓은 진행도는 방에 남고, 이후에는 인증과 방 보기가 끝나요.'
          : '시작 전에 나가면 이 방은 취소되고, 모두 새 방을 만들 수 있어요.',
      confirmLabel: '나가기',
    );
    if (!ok) return;
    await _run(() => widget.rooms.leave(widget.roomId));
    if (mounted) Navigator.of(context).pop();
  }

  Future<bool> _ask(String title, String message, {required String confirmLabel}) =>
      showJdConfirm(context, title: title, message: message, confirmLabel: confirmLabel, destructive: true);

  Future<void> _deletePhoto(MyCheckin c) async {
    final ok = await _ask('사진을 삭제할까요?',
        '사진과 메모가 지워져요. 완료 체크와 이미 쌓인 진행도는 그대로 남아요.',
        confirmLabel: '삭제');
    if (!ok) return;
    await _run(() => widget.rooms.deletePhoto(widget.roomId, c.date), done: '사진을 삭제했어요');
    await _load();
  }

  Future<void> _cancelCheckin(MyCheckin c) async {
    final ok = await _ask('인증을 취소할까요?',
        '완료 체크가 취소되고 사진·메모가 지워져요. 현재 인증 수는 줄지만, 이미 쌓인 진행도는 남아요. '
        '오늘 인증이라면 남은 사진 올리기 횟수 안에서 다시 인증할 수 있어요.',
        confirmLabel: '인증 취소하기');
    if (!ok) return;
    await _run(() => widget.rooms.cancelCheckin(widget.roomId, c.date), done: '인증을 취소했어요');
    await _load();
  }

  Future<void> _openCheckIn() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CheckInScreen(
          rooms: widget.rooms,
          roomId: widget.roomId,
          mode: _summary?.checkinMode ?? CheckinMode.result,
          kind: _summary?.kind ?? ChallengeKind.tidy,
          title: _summary?.title ?? '책상 한 구역 정리',
          captureOnly: _summary?.captureOnly ?? false,
          friends: [for (final m in _members) if (!m.isMe) m],
        ),
      ),
    );
    if (saved == true) {
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('오늘 인증했어요. 함께 진행도가 올라갔어요')),
        );
      }
    }
  }

  /// 모집·예약·진행·종료된 방에서 단톡방을 열 수 있다.
  bool _chatOpen(RoomSummary? s) {
    if (s == null) return false;
    final status = s.statusAt(widget.now());
    return status != RoomStatus.cancelled && status != RoomStatus.expired;
  }

  /// 방 안의 탭: 피드, 채팅, 기록
  late final TabController _tabs = TabController(length: 3, vsync: this)..addListener(_onTab);
  static const _feedTab = 0;
  static const _chatTab = 1;

  /// 채팅 탭을 한 번 열면 그 뒤로는 대화를 붙잡아 둔다(탭을 오가도 다시 불러오지 않게).
  bool _chatBuilt = false;

  void _onTab() {
    if (_tabs.indexIsChanging) return;
    if (_tabs.index == _chatTab) {
      // 채팅을 보는 동안은 안 읽은 수를 세지 않는다.
      _chatBuilt = true;
      _unread = 0;
    } else if (_tabs.previousIndex == _chatTab) {
      _markChatSeen();
    }
    setState(() {});
  }

  /// 오늘(한국 날짜) 내 인증이 있는지
  bool get _doneToday {
    final today = kstDay(widget.now());
    return _mine.any((c) => c.valid && sameDate(c.date, today));
  }

  /// 오늘 인증한 참가자
  bool _memberDoneToday(RoomMember m) {
    if (m.isMe) return _doneToday;
    return _todayFeed().any((f) => f.nickname == m.nickname && f.nicknameNo == m.nicknameNo);
  }

  String _headerLine(RoomSummary s, RoomStatus status) {
    final people = '참가자 ${_members.length}명';
    return switch (status) {
      RoomStatus.recruiting => '모집 중 · ${_members.length}/4명',
      RoomStatus.scheduled => '시작 예정 · $people',
      RoomStatus.active => '${roomDayNumber(s, widget.now()) ?? 1}일차 / ${s.days}일 · $people',
      RoomStatus.finished => '${s.days}일 챌린지 끝 · $people',
      _ => people,
    };
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final status = summary?.statusAt(widget.now());
    final me = _members.where((m) => m.isMe).firstOrNull;
    final onChat = _tabs.index == _chatTab;
    return AvatarRoom(
      roomId: widget.roomId,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: Navigator.of(context).canPop() ? 0 : null,
          title: summary == null
              ? const Text('챌린지')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${_round.round > 1 ? '${_round.round}회차 · ' : ''}${summary.title}',
                        key: const Key('roomTitle'), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(_headerLine(summary, status!),
                        key: const Key('roomHeaderLine'),
                        style: TextStyle(fontSize: 12, color: JdColors.subtle, fontWeight: FontWeight.w500)),
                  ],
                ),
          actions: [
            PopupMenuButton<String>(
              key: const Key('roomMenu'),
              tooltip: '더보기',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (v) => switch (v) {
                'refresh' => _load(),
                'place' => _editPlace(),
                'leave' => _leave(),
                _ => null,
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'refresh', child: Text('새로고침')),
                if (summary != null &&
                    summary.isHost &&
                    (status == RoomStatus.recruiting || status == RoomStatus.scheduled || status == RoomStatus.active))
                  const PopupMenuItem(value: 'place', child: Text('인증 장소 정하기')),
                if (summary != null && status != RoomStatus.finished && me != null)
                  PopupMenuItem(
                      value: 'leave', enabled: !_busy, child: Text('방 나가기', style: TextStyle(color: Colors.red.shade700))),
              ],
            ),
          ],
        ),
        body: summary == null
            ? Center(
                child: _loadFailed
                    ? TextButton.icon(
                        onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('방 정보를 다시 불러오기'))
                    : const CircularProgressIndicator(),
              )
            : SeaBackdrop(
                child: Column(
                  children: [
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: onChat ? _slimHeader(summary, status!) : _cachedHeader(summary, status!),
                    ),
                    _tabBar(),
                    Expanded(
                      child: IndexedStack(
                        index: _tabs.index,
                        children: [
                          RefreshIndicator(onRefresh: _load, child: _feedView(summary, status, me)),
                          _chatBuilt && _chatOpen(summary)
                              ? ChatScreen(
                                  chat: _chat,
                                  roomId: widget.roomId,
                                  rooms: widget.rooms,
                                  title: '${summary.challengeName} 챌린지',
                                  members: _members,
                                  embedded: true,
                                  active: onChat,
                                )
                              : _chatOpen(summary)
                                  ? const SizedBox.shrink()
                                  : Center(
                                      child: Text('이 방은 대화를 열 수 없어요', style: TextStyle(color: JdColors.subtle))),
                          RefreshIndicator(onRefresh: _load, child: _recordView(summary, status)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        bottomNavigationBar:
            status == RoomStatus.active && _tabs.index == _feedTab && (_mineLoaded || _mineFailed) ? _checkInBar() : null,
      ),
    );
  }

  /// 피드 아래에 고정: 아직이면 오늘 인증하기, 했으면 완료 상태.
  Widget _checkInBar() {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: JdColors.paper,
        border: Border(top: BorderSide(color: JdColors.edge)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: !_mineLoaded
              // 내 인증 내역을 못 받았으면 '인증 전'으로 단정하지 않고 다시 받게 한다.
              ? SizedBox(
                  key: const Key('mineRetry'),
                  height: 52,
                  child: TextButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('오늘 인증 여부를 불러오지 못했어요. 다시 불러오기'),
                  ),
                )
              : _doneToday
              ? Container(
                  key: const Key('checkedToday'),
                  height: 52,
                  decoration: ShapeDecoration(color: JdColors.cream, shape: JdShapes.key),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle_rounded, color: JdColors.leaf),
                      const SizedBox(width: 8),
                      const Text('오늘 인증을 완료했어요', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    ],
                  ),
                )
              : SkinPrimaryButton(
                  color: JdColors.together,
                  onPressed: _busy ? null : _openCheckIn,
                  icon: Icons.photo_camera_outlined,
                  label: '오늘 인증하기',
                ),
        ),
      ),
    );
  }

  Widget _tabBar() {
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: JdColors.edge))),
      child: TabBar(
        controller: _tabs,
        labelStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        labelColor: JdColors.ink,
        unselectedLabelColor: JdColors.subtle,
        indicatorColor: JdColors.ink,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: Colors.transparent,
        tabs: [
          const Tab(text: '피드', height: 44),
          Tab(
            height: 44,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('채팅'),
                if (_unread > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    key: const Key('chatUnread'),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: ShapeDecoration(color: Colors.red.shade700, shape: const StadiumBorder()),
                    child: Text(_unread > 99 ? '99+' : '$_unread',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                  ),
                ],
              ],
            ),
          ),
          const Tab(text: '기록', height: 44),
        ],
      ),
    );
  }

  /// 방 위쪽: 공동 진행도 그래픽과 참가자별 오늘 인증.
  /// 진행도·참가자 영역. 방 요약·참가자·피드·내 인증이 그대로면 만들어 둔 것을 다시 써서 다시 그리지 않는다.
  (List<Object?>, Widget)? _headerCache;

  Widget _cachedHeader(RoomSummary s, RoomStatus status) {
    final deps = <Object?>[s, status, _members, _feed, _mine, kstDay(widget.now()), _busy];
    final cached = _headerCache;
    if (cached != null && cached.$1.length == deps.length) {
      var same = true;
      for (var i = 0; i < deps.length; i++) {
        final a = cached.$1[i], b = deps[i];
        if (!(identical(a, b) || (a is DateTime && a == b) || (a is bool && a == b))) {
          same = false;
          break;
        }
      }
      if (same) return cached.$2;
    }
    final header = _header(s, status);
    _headerCache = (deps, header);
    return header;
  }

  Widget _header(RoomSummary s, RoomStatus status) {
    final showProgress = status == RoomStatus.active || status == RoomStatus.finished;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showProgress)
            _ProgressCard(summary: s)
          else
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(roomStatusTitle(status),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                  const SizedBox(height: 4),
                  Text(_statusDetail(s, status), style: TextStyle(fontSize: 13, color: JdColors.subtle)),
                ],
              ),
            ),
          const SizedBox(height: 10),
          _TodayMembers(
            members: _members,
            roomId: widget.roomId,
            showChecks: status == RoomStatus.active,
            doneOf: _memberDoneToday,
          ),
        ],
      ),
    );
  }

  /// 채팅 중에는 진행도와 참가자를 한 줄로 줄여 대화 공간을 넓힌다.
  Widget _slimHeader(RoomSummary s, RoomStatus status) {
    final goal = s.goal ?? s.totalElements;
    final ratio = goal <= 0 ? 0.0 : (s.earned / goal).clamp(0.0, 1.0).toDouble();
    final active = status == RoomStatus.active;
    final today = active ? _members.where(_memberDoneToday).length : 0;
    return Padding(
      key: const Key('slimHeader'),
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
      child: Row(
        children: [
          Icon(Icons.groups_rounded, size: 18, color: JdColors.together),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              status == RoomStatus.active || status == RoomStatus.finished
                  ? '함께 ${(ratio * 100).round()}% · ${s.earned}/$goal회${active ? ' · 오늘 $today/${_members.length}명 인증' : ''}'
                  : roomStatusTitle(status),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: JdColors.subtle),
            ),
          ),
        ],
      ),
    );
  }

  /// 피드 카드는 한 번에 [_feedPage]장씩 보여 주고, 끝에 가까워지면 더 붙인다.
  static const _feedPage = 10;
  int _feedShown = _feedPage;

  /// 내용이 그대로인 피드 카드는 만들어 둔 위젯을 다시 써서 다시 그리지 않는다.
  final _cards = <String, (FeedItem, int, Widget)>{};

  Widget _card(FeedItem item) {
    final index = _avatarIndexOf(item);
    final cached = _cards[item.key];
    if (cached != null && identical(cached.$1, item) && cached.$2 == index) return cached.$3;
    final card = FeedCard(
      key: ValueKey(item.key),
      item: item,
      avatarIndex: index,
      onReact: (r) => _react(item, r),
    );
    _cards[item.key] = (item, index, card);
    return card;
  }

  Widget _feedView(RoomSummary s, RoomStatus status, RoomMember? me) {
    final showChecks = status != RoomStatus.recruiting;
    final top = <Widget>[
        for (final invite in _invites)
          TogetherInviteCard(invite: invite, busy: _busy, onAnswer: (accept) => _answer(invite, accept)),
        if (status == RoomStatus.recruiting) ...[
          _InviteCard(code: s.inviteCode, link: inviteLink(kIsWeb ? Uri.base : Uri.parse(webAppUrl), s.inviteCode)),
          const SizedBox(height: 12),
          if (s.isHost)
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: JdColors.together),
              onPressed: _busy || _members.isEmpty ? null : _confirmStart,
              child: Text(_members.length == 1 ? '혼자 시작 확정' : '이 인원으로 시작 확정'),
            ),
        ],
        // 장소를 정했으면 모두에게 보이고, 아직이면 모집 중에만 방장에게 권한다(그 뒤로는 더보기 메뉴에서).
        if ((status == RoomStatus.recruiting || status == RoomStatus.scheduled || status == RoomStatus.active) &&
            (_place != null || (s.isHost && status == RoomStatus.recruiting)))
          RoomPlaceCard(place: _place, isHost: s.isHost, onEdit: _editPlace),
        if (showChecks) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              const Text('방 피드', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: ShapeDecoration(color: JdColors.togetherChip, shape: JdShapes.tag),
                child: Text(
                    s.captureOnly && s.checkinMode != CheckinMode.light
                        ? '${s.checkinMode.label} · 바로 찍기'
                        : s.checkinMode.label,
                    style: TextStyle(fontSize: 12, color: JdColors.togetherText, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (status == RoomStatus.active && _todayFeed().isNotEmpty)
            TodayCollage(items: _todayFeed(), memberCount: _members.length, avatarIndexOf: _avatarIndexOf),
          if (!_feedLoaded && _feedFailed)
            Center(
              child: TextButton.icon(
                key: const Key('feedRetry'),
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('피드를 불러오지 못했어요. 다시 불러오기'),
              ),
            )
          else if (!_feedLoaded)
            const Padding(
              key: Key('feedLoading'),
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_feed.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                  status == RoomStatus.scheduled ? '시작하면 친구들 인증이 여기에 올라와요.' : '아직 인증이 없어요. 첫 인증을 올려 보세요!',
                  style: TextStyle(color: JdColors.faint)),
            ),
        ],
    ];
    final bottom = <Widget>[
        if (status == RoomStatus.finished && me != null) ...[
          const SizedBox(height: 12),
          _round.nextRoomId != null
              ? FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: JdColors.together),
                  onPressed: () => _openRoom(_round.nextRoomId!),
                  icon: const Icon(Icons.arrow_forward),
                  label: Text('${_round.round + 1}회차 방으로 가기'),
                )
              : FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: JdColors.together),
                  onPressed: _busy ? null : () => _restart(s, me),
                  icon: const Icon(Icons.replay),
                  label: const Text('같은 친구들과 다시 하기'),
                ),
        ],
    ];
    final feed = showChecks && _feedLoaded ? _feed : const <FeedItem>[];
    final shown = feed.length < _feedShown ? feed.length : _feedShown;
    // 화면에 보이는 칸만 만든다. 피드가 길어도 처음에는 몇 장만 만들고, 내려가면 더 붙인다.
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      itemCount: top.length + shown + bottom.length,
      itemBuilder: (context, i) {
        if (i < top.length) return top[i];
        final c = i - top.length;
        if (c < shown) {
          if (c == shown - 1 && shown < feed.length) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _feedShown == shown) setState(() => _feedShown += _feedPage);
            });
          }
          return _card(feed[c]);
        }
        return bottom[c - shown];
      },
    );
  }

  /// 기록 탭: 일차별 인증 현황(실제 인증 날짜 기준), 참가자별 누적 인증, 내 인증 관리.
  Widget _recordView(RoomSummary s, RoomStatus status) {
    // 피드와 내 인증을 받기 전에는 0으로 보이지 않게 기다린다.
    if (status != RoomStatus.recruiting && (!_feedLoaded || !_mineLoaded)) {
      final failed = (!_feedLoaded && _feedFailed) || (!_mineLoaded && _mineFailed);
      return ListView(children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Center(
            child: failed
                ? TextButton.icon(
                    onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('기록을 불러오지 못했어요. 다시 불러오기'))
                : const CircularProgressIndicator(),
          ),
        ),
      ]);
    }
    final now = widget.now();
    final start = s.startsAt == null ? null : kstDay(s.startsAt!);
    final today = kstDay(now);
    final days = s.days;
    final todayIndex = start == null ? -1 : today.difference(start).inDays;
    // 참가자별로 인증한 날(일차). 피드의 실제 날짜로만 센다.
    final daysOf = <String, Set<int>>{};
    final perDay = List.filled(days, 0);
    if (start != null) {
      for (final f in _feed) {
        final d = DateTime.utc(f.date.year, f.date.month, f.date.day).difference(start).inDays;
        if (d < 0 || d >= days) continue;
        perDay[d]++;
        (daysOf['${f.nickname}#${f.nicknameNo}'] ??= {}).add(d);
      }
      for (final c in _mine) {
        if (!c.valid) continue;
        final d = DateTime.utc(c.date.year, c.date.month, c.date.day).difference(start).inDays;
        final me = _members.where((m) => m.isMe).firstOrNull;
        if (me != null && d >= 0 && d < days) (daysOf['${me.nickname}#${me.nicknameNo}'] ??= {}).add(d);
      }
    }
    final members = s.activeCount;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        if (start == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('챌린지가 시작되면 날마다 누가 인증했는지 여기에 쌓여요.', style: TextStyle(color: JdColors.subtle)),
          )
        else ...[
          const Text('일차별 인증', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.all(14),
            child: days > 7
                ? _DayGrid(perDay: perDay, members: members, todayIndex: todayIndex)
                : Row(
                    children: [
                      for (var d = 0; d < days; d++) ...[
                        if (d > 0) SizedBox(width: days > 3 ? 4 : 8),
                        Expanded(
                          child: _DayCell(
                            key: Key('day$d'),
                            compact: days > 3,
                            label: days > 3 ? '${d + 1}일' : '${d + 1}일차',
                            done: perDay[d],
                            members: members,
                            today: d == todayIndex,
                            future: d > todayIndex,
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
        const SizedBox(height: 20),
        Row(
          children: [
            Text('참가자 ${_members.length}명', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const Spacer(),
            if (start != null) Text('누적 인증', style: TextStyle(fontSize: 12, color: JdColors.faint)),
          ],
        ),
        const SizedBox(height: 6),
        for (final (i, m) in _members.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                if (m.isMe && ProfilePhotos.instance != null)
                  _MyRoomAvatar(roomId: widget.roomId, member: m, index: i)
                else
                  FriendAvatar(name: m.nickname, index: i, size: 40, roomId: widget.roomId, nicknameNo: m.nicknameNo),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${m.displayName}${m.isMe ? ' (나)' : ''}', style: const TextStyle(fontSize: 15)),
                      Text(
                        '${m.isHost ? '방장' : '참가자'}${start != null ? ' · 인증 ${m.checkins}회' : ''}',
                        style: TextStyle(fontSize: 12, color: JdColors.faint),
                      ),
                    ],
                  ),
                ),
                if (start != null && days > 7)
                  Text('${m.checkins} / $days',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: JdColors.togetherText))
                else if (start != null)
                  // 실제로 인증한 날만 채운다(누적 횟수를 날짜처럼 그리지 않는다).
                  for (var d = 0; d < days; d++) ...[
                    SizedBox(width: days > 3 ? 3 : 6),
                    CheckSquare(
                      key: Key('memberDay-${m.displayName}-$d'),
                      checked: daysOf['${m.nickname}#${m.nicknameNo}']?.contains(d) ?? false,
                      color: JdColors.togetherFill,
                      size: days > 3 ? 18 : 26,
                    ),
                  ],
              ],
            ),
          ),
        if (_mine.isNotEmpty) ...[
          const SizedBox(height: 20),
          const Text('내 인증', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          for (final c in _mine)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Row(
                children: [
                  CheckSquare(checked: c.valid, color: JdColors.togetherFill),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${c.date.month}/${c.date.day} ${c.valid ? '인증 완료' : '인증 취소됨'}',
                            style: TextStyle(fontSize: 15, color: c.valid ? JdColors.ink : JdColors.faint)),
                        Text(
                          c.valid ? (c.hasPhoto ? '사진 있음' : '사진 삭제됨 · 완료 체크 유지') : '쌓인 진행도는 남아 있어요',
                          style: TextStyle(fontSize: 12, color: JdColors.faint),
                        ),
                      ],
                    ),
                  ),
                  if (c.valid)
                    PopupMenuButton<String>(
                      tooltip: '인증 관리',
                      onSelected: (v) => v == 'photo' ? _deletePhoto(c) : _cancelCheckin(c),
                      itemBuilder: (_) => [
                        if (c.hasPhoto) const PopupMenuItem(value: 'photo', child: Text('사진 삭제')),
                        const PopupMenuItem(value: 'cancel', child: Text('인증 취소')),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  /// 다시 하기: 지난 설정을 채운 화면에서 고친 뒤 다음 회차 방을 만들고 그 방으로 간다.
  Future<void> _restart(RoomSummary s, RoomMember me) async {
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(
      builder: (_) => RoomEntryScreen(rooms: widget.rooms, restartFrom: s, nickname: me.nickname),
    ));
    if (id == null || !mounted) return;
    await _openRoom(id);
  }

  /// 이 방 화면을 다음 회차 방 화면으로 바꾼다.
  Future<void> _openRoom(String id) => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => RoomScreen(
            rooms: widget.rooms, roomId: id, now: widget.now, autoRefresh: widget.autoRefresh, chat: widget.chat),
      ));

  String _statusDetail(RoomSummary s, RoomStatus status) => switch (status) {
        RoomStatus.recruiting =>
          '혼자서도, 최대 4명까지 함께해도 좋아요. 방장이 시작을 확정해요. ${formatDateTime(s.recruitExpiresAt.toLocal())}까지 모집해요.',
        RoomStatus.scheduled => '${formatDateTime(s.startsAt!.toLocal())}에 시작해서 ${s.days}일 동안 진행해요.',
        RoomStatus.active => '하루 한 번, ${withObject(s.title)} 하고 ${switch (s.checkinMode) {
            CheckinMode.result => '사진이나 짧은 동영상으로',
            CheckinMode.beforeAfter => '전후 사진으로',
            CheckinMode.light => '한 줄로',
          }} 인증해요. ${formatDateTime(s.endsAt!.toLocal())}에 끝나요.',
        RoomStatus.finished => s.goalReachedAt != null
            ? '공동 목표를 달성했어요! 진행도와 단톡방, 인증 기록은 기록 탭에서 언제든 다시 볼 수 있어요.'
            : '쌓인 진행도와 단톡방, 인증 기록은 기록 탭에서 언제든 다시 볼 수 있어요.',
        RoomStatus.cancelled => '새 방을 만들 수 있어요.',
        RoomStatus.expired => '새 방을 만들 수 있어요.',
      };
}

/// 참가자 목록의 내 사진. 누르면 이 방에서만 쓸 사진을 고른다.
class _MyRoomAvatar extends StatelessWidget {
  const _MyRoomAvatar({required this.roomId, required this.member, required this.index});

  final String roomId;
  final RoomMember member;
  final int index;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '이 방 프로필 사진 바꾸기',
      child: InkWell(
        onTap: () => showRoomPhotoSheet(context, roomId: roomId, nickname: member.nickname),
        customBorder: const CircleBorder(),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            ExcludeSemantics(
              child: FriendAvatar(
                  name: member.nickname, index: index, size: 44, roomId: roomId, nicknameNo: member.nicknameNo),
            ),
            Positioned(
              right: -3,
              bottom: -3,
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: ShapeDecoration(
                  color: JdColors.cream,
                  shape: CircleBorder(side: BorderSide(color: JdColors.seam, width: 1.5)),
                ),
                child: Icon(Icons.photo_camera_outlined, size: 12, color: JdColors.subtle),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InviteCard extends StatelessWidget {
  const _InviteCard({required this.code, required this.link});

  final String code;
  final String link;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: ShapeDecoration(color: JdColors.cream, shape: JdShapes.card),
      child: Column(
        children: [
          CategoryChip.together(label: '친구 초대'),
          const SizedBox(height: 12),
          const Text('친구가 카메라로 찍으면 바로 참가 화면이 열려요',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: Color(0xFF4A5056))),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: ShapeDecoration(color: Colors.white, shape: JdShapes.soft),
            child: QrImageView(key: const Key('inviteQr'), data: link, size: 190),
          ),
          const SizedBox(height: 14),
          SelectableText(code, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 4)),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('초대 링크를 복사했어요')));
              }
            },
            icon: const Icon(Icons.link),
            label: const Text('초대 링크 복사'),
          ),
        ],
      ),
    );
  }
}

/// 함께 진행도: 테마별 그래픽(원형 그래프 또는 바다 수조)과 실제 달성률, 쌓인 횟수 / 목표 횟수.
class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.summary});

  final RoomSummary summary;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    // 진행도는 공동 목표 기준: 목표를 채우면 100%
    final goal = s.goal ?? s.totalElements;
    final ratio = goal <= 0 ? 0.0 : (s.earned / goal).clamp(0.0, 1.0).toDouble();
    final left = (goal - s.earned).clamp(0, goal);

    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        children: [
          if (JdColors.ocean)
            SeaTank(value: ratio, label: '${(ratio * 100).round()}%', size: const Size(104, 90))
          else
            SizedBox(
              width: 92,
              height: 92,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: ratio),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) => CircularProgressIndicator(
                      value: v,
                      strokeWidth: 10,
                      strokeCap: StrokeCap.butt,
                      backgroundColor: JdColors.togetherEmpty,
                      color: JdColors.together,
                    ),
                  ),
                  Center(
                    child: Text('${(ratio * 100).round()}%',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('함께 진행도',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: JdColors.ocean ? JdColors.woodText : JdColors.togetherText)),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('${s.earned} / $goal',
                        key: const Key('progressText'),
                        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 3),
                    Text('회', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: JdColors.subtle)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  s.goalReachedAt != null || left == 0 ? '공동 목표 달성! 배지를 받았어요' : '공동 목표까지 $left회 남았어요',
                  style: const TextStyle(fontSize: 13, color: Color(0xFF4A5056)),
                ),
                if (s.startCount != null && s.activeCount < s.startCount!)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('참가자가 나가서 목표를 조정했어요. 쌓인 진행도는 그대로예요.',
                        style: TextStyle(fontSize: 11, color: JdColors.faint)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 참가자별 오늘 인증: 얼굴과 이름, 인증했으면 체크 표시.
class _TodayMembers extends StatelessWidget {
  const _TodayMembers({required this.members, required this.roomId, required this.showChecks, required this.doneOf});

  final List<RoomMember> members;
  final String roomId;
  final bool showChecks;
  final bool Function(RoomMember) doneOf;

  @override
  Widget build(BuildContext context) {
    final done = members.where(doneOf).length;
    return Row(
      children: [
        for (final (i, m) in members.indexed)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Semantics(
              label: '${m.displayName}${showChecks ? (doneOf(m) ? ' 오늘 인증함' : ' 아직 인증 전') : ''}',
              child: ExcludeSemantics(
                child: SizedBox(
                  width: 48,
                  child: Column(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Opacity(
                            opacity: showChecks && !doneOf(m) ? 0.55 : 1,
                            child: FriendAvatar(
                                name: m.nickname, index: i, size: 38, roomId: roomId, nicknameNo: m.nicknameNo),
                          ),
                          if (showChecks && doneOf(m))
                            Positioned(
                              right: -4,
                              bottom: -2,
                              child: Container(
                                key: Key('todayDone-${m.displayName}'),
                                width: 18,
                                height: 18,
                                decoration: ShapeDecoration(
                                  color: JdColors.leaf,
                                  shape: CircleBorder(side: BorderSide(color: JdColors.paper, width: 2)),
                                ),
                                child: const Icon(Icons.check_rounded, size: 12, color: Colors.white),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(m.isMe ? '나' : m.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: JdColors.subtle, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const Spacer(),
        if (showChecks)
          Text('오늘 $done/${members.length}명',
              key: const Key('todayCount'),
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: JdColors.togetherText)),
      ],
    );
  }
}

/// 일차 칸 모양: 오늘은 짙은 테두리, 나머지는 얇은 테두리.
RoundedRectangleBorder _dayShape(bool today) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(8),
    side: BorderSide(color: today ? JdColors.woodText : JdColors.edge, width: 1.5));

/// 8일 이상 챌린지: 한 줄에 7칸씩 달력처럼. 모두 인증한 날은 진하게, 일부만 한 날은 옅게 칠한다.
class _DayGrid extends StatelessWidget {
  const _DayGrid({required this.perDay, required this.members, required this.todayIndex});

  final List<int> perDay;
  final int members;
  final int todayIndex;

  @override
  Widget build(BuildContext context) {
    final allDays = perDay.where((n) => members > 0 && n >= members).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('모두 인증한 날 $allDays일 · ${(todayIndex + 1).clamp(0, perDay.length)}일째 진행 중',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: JdColors.togetherText)),
        const SizedBox(height: 8),
        GridView.count(
          key: const Key('dayGrid'),
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          children: [
            for (var d = 0; d < perDay.length; d++)
              Container(
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: d > todayIndex
                      ? JdColors.paper
                      : members > 0 && perDay[d] >= members
                          ? JdColors.together
                          : perDay[d] > 0
                              ? JdColors.togetherChip
                              : JdColors.paper,
                  shape: _dayShape(d == todayIndex),
                ),
                child: Text('${d + 1}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: members > 0 && perDay[d] >= members && d <= todayIndex
                          ? Colors.white
                          : d > todayIndex
                              ? JdColors.faint
                              : JdColors.ink,
                    )),
              ),
          ],
        ),
      ],
    );
  }
}

/// 일차 칸: "2일차 · 2/3명"과 인원만큼 채운 점
class _DayCell extends StatelessWidget {
  const _DayCell({
    super.key,
    required this.label,
    required this.done,
    required this.members,
    required this.today,
    required this.future,
    this.compact = false,
  });

  /// 5·7일 챌린지는 칸이 좁아서 점 대신 숫자만 보여 준다.
  final bool compact;
  final String label;
  final int done;
  final int members;
  final bool today;
  final bool future;

  @override
  Widget build(BuildContext context) {
    final all = members > 0 && done >= members;
    if (compact) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: ShapeDecoration(color: all ? JdColors.together : JdColors.paper, shape: _dayShape(today)),
        child: Column(
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: all ? Colors.white : (future ? JdColors.faint : JdColors.togetherText))),
            const SizedBox(height: 4),
            Text(future ? '-' : '$done/$members',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: all ? Colors.white : JdColors.ink)),
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: ShapeDecoration(color: all ? JdColors.together : JdColors.paper, shape: _dayShape(today)),
      child: Column(
        children: [
          Text(today ? '$label · 오늘' : label,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: all ? Colors.white : (future ? JdColors.faint : JdColors.togetherText))),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < members; i++)
                Container(
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: i < done ? (all ? Colors.white : JdColors.togetherFill) : (all ? Colors.white38 : JdColors.togetherEmpty),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(future ? '-' : '$done/$members명',
              style: TextStyle(fontSize: 12, color: all ? Colors.white : JdColors.subtle)),
        ],
      ),
    );
  }
}

/// 시작 확정 창의 고르기 칸 (오늘부터 / 내일부터).
class _StartOption extends StatelessWidget {
  const _StartOption({
    super.key,
    required this.title,
    required this.note,
    required this.recommended,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String note;
  final bool recommended;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? JdColors.togetherChip : JdColors.cream,
      shape: JdShapes.round(14, BorderSide(color: selected ? JdColors.together : JdColors.edgeStrong, width: selected ? 1.5 : 1)),
      child: InkWell(
        customBorder: JdShapes.round(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: JdColors.ink)),
                      if (recommended) ...[
                        const SizedBox(width: 6),
                        Text('추천', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: JdColors.together)),
                      ],
                    ]),
                    const SizedBox(height: 2),
                    Text(note, style: TextStyle(fontSize: 13, color: JdColors.subtle)),
                  ],
                ),
              ),
              Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                  color: selected ? JdColors.together : JdColors.faint),
            ],
          ),
        ),
      ),
    );
  }
}
