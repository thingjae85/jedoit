import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../models/room.dart';
import '../services/chat_service.dart';
import '../services/profile_photos.dart';
import '../services/room_service.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/jd_widgets.dart';
import '../widgets/pixel_ui.dart';
import '../widgets/place_setup.dart';
import '../widgets/profile_photo.dart';
import '../widgets/room_feed.dart';
import '../widgets/skin.dart';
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
    this.autoRefresh = const Duration(seconds: 8),
    this.chat,
  });

  final RoomService rooms;

  /// 단톡방. 비워 두면 단톡방을 열 때 Supabase로 만든다.
  final ChatService? chat;
  final String roomId;
  final DateTime Function() now;

  /// 방 화면을 보는 동안 피드를 다시 불러오는 간격. null이면 끈다.
  final Duration? autoRefresh;

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  RoomSummary? _summary;
  List<RoomMember> _members = [];
  List<MyCheckin> _mine = [];
  List<FeedItem> _feed = [];
  RoomRound _round = const RoomRound();
  bool _loadFailed = false;
  bool _busy = false;
  Timer? _timer;
  bool _refreshing = false;

  /// 단톡방에서 아직 안 읽은 친구 메시지 수. 이 기기에서 마지막으로 본 메시지 번호 뒤부터 센다.
  int _unread = 0;
  int? _seenChatId;

  ChatService get _chat => widget.chat ?? SupabaseChatService();
  String get _seenKey => 'jeoduit.chatSeen.${widget.roomId}';

  @override
  void initState() {
    super.initState();
    _load().then((_) => _checkUnread());
    final every = widget.autoRefresh;
    if (every != null) _timer = Timer.periodic(every, (_) => _autoRefresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// 친구가 들어오거나 인증하면 새로고침 없이 화면에 나타나고, 알림을 띄운다.
  /// 단톡방의 안 읽은 메시지 수도 이때 다시 센다.
  Future<void> _autoRefresh() async {
    final s = _summary;
    if (_refreshing || _busy || s == null) return;
    final status = s.statusAt(widget.now());
    if (status != RoomStatus.active && status != RoomStatus.recruiting && status != RoomStatus.scheduled) return;
    _refreshing = true;
    try {
      final beforeFeed = {for (final f in _feed) f.key};
      final beforeMembers = {for (final m in _members) m.displayName};
      await _load();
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
      await _checkUnread();
    } finally {
      _refreshing = false;
    }
  }

  /// 마지막으로 본 뒤 친구가 보낸 메시지 수를 센다. 못 세면 그대로 둔다.
  Future<void> _checkUnread() async {
    if (!_chatOpen(_summary)) return;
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
    final i = _feed.indexWhere((f) => f.key == item.key);
    if (i < 0) return;
    setState(() => _feed[i] = item.withReaction(r, !item.mine(r)));
    try {
      final on = await widget.rooms.toggleReaction(widget.roomId, item, r);
      final j = _feed.indexWhere((f) => f.key == item.key);
      if (mounted && j >= 0) setState(() => _feed[j] = item.withReaction(r, on));
    } catch (e) {
      final j = _feed.indexWhere((f) => f.key == item.key);
      if (!mounted) return;
      if (j >= 0) setState(() => _feed[j] = item);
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

  Future<void> _load() async {
    try {
      final s = await widget.rooms.summary(widget.roomId);
      final m = await widget.rooms.members(widget.roomId);
      // 새로 들어온 친구나 바뀐 사진이 있으면 프로필 사진도 다시 불러온다.
      ProfilePhotos.instance?.ensure(widget.roomId);
      // 내 인증 목록을 못 불러와도 방 화면은 보여 준다.
      var mine = <MyCheckin>[];
      var feed = <FeedItem>[];
      if (s.status != RoomStatus.recruiting) {
        try {
          mine = await widget.rooms.myCheckins(widget.roomId);
        } catch (_) {}
        try {
          feed = await widget.rooms.feed(widget.roomId);
        } catch (_) {}
      }
      var round = _round;
      try {
        round = await widget.rooms.round(widget.roomId);
      } catch (_) {}
      var place = _place;
      try {
        place = await widget.rooms.place(widget.roomId);
      } catch (_) {}
      var invites = <TogetherInvite>[];
      if (s.status == RoomStatus.active || s.status == RoomStatus.scheduled) {
        try {
          invites = await widget.rooms.togetherInvites(widget.roomId);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _summary = s;
        _members = m;
        _round = round;
        _place = place;
        _invites = invites;
        _mine = mine;
        _feed = feed;
        _loadFailed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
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
        Widget choice(bool t) {
          final label = Text(t ? '내일부터' : '오늘부터');
          void pick() => Navigator.of(ctx).pop(t);
          return t == late
              ? FilledButton(key: Key(t ? 'startTomorrow' : 'startToday'), onPressed: pick, child: label)
              : OutlinedButton(key: Key(t ? 'startTomorrow' : 'startToday'), onPressed: pick, child: label);
        }

        return AlertDialog(
          title: const Text('언제부터 시작할까요?'),
          content: Text('지금 참가한 ${_members.length}명으로 $days일 동안 진행해요.\n'
              '오늘부터: 오늘이 1일차예요.\n'
              '내일부터: 내일 0시에 시작해요.${late ? ' 저녁이라 내일부터를 추천해요.' : ''}\n'
              '확정 후에는 새로 참가할 수 없어요.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('취소')),
            choice(false),
            choice(true),
          ],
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
    );
    if (!ok) return;
    await _run(() => widget.rooms.leave(widget.roomId));
    if (mounted) Navigator.of(context).pop();
  }

  Future<bool> _ask(String title, String message) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('확인')),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _deletePhoto(MyCheckin c) async {
    final ok = await _ask('사진을 삭제할까요?',
        '사진과 메모가 지워져요. 완료 체크와 이미 쌓인 진행도는 그대로 남아요.');
    if (!ok) return;
    await _run(() => widget.rooms.deletePhoto(widget.roomId, c.date), done: '사진을 삭제했어요');
    await _load();
  }

  Future<void> _cancelCheckin(MyCheckin c) async {
    final ok = await _ask('인증을 취소할까요?',
        '완료 체크가 취소되고 사진·메모가 지워져요. 현재 인증 수는 줄지만, 이미 쌓인 진행도는 남아요. '
        '오늘 인증이라면 남은 사진 올리기 횟수 안에서 다시 인증할 수 있어요.');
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

  Future<void> _openChat() async {
    final s = _summary;
    setState(() => _unread = 0);
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AvatarRoom(
        roomId: widget.roomId,
        child: ChatScreen(
          chat: _chat,
          roomId: widget.roomId,
          rooms: widget.rooms,
          title: s == null ? '챌린지' : '${s.challengeName} 챌린지',
          members: _members,
        ),
      ),
    ));
    await _markChatSeen();
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return AvatarRoom(
      roomId: widget.roomId,
      child: Scaffold(
      appBar: AppBar(
        title: Text(summary == null
            ? '챌린지'
            : '${_round.round > 1 ? '${_round.round}회차 · ' : ''}${summary.challengeName} 챌린지'),
        actions: [
          if (_chatOpen(summary))
            IconButton(
              tooltip: _unread > 0 ? '단톡방 (안 읽은 메시지 $_unread개)' : '단톡방',
              onPressed: _openChat,
              icon: Badge(
                isLabelVisible: _unread > 0,
                label: Text(_unread > 99 ? '99+' : '$_unread'),
                child: const Icon(Icons.chat_bubble_outline),
              ),
            ),
          IconButton(tooltip: '새로고침', onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: summary == null
          ? Center(
              child: _loadFailed
                  ? TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('방 정보를 다시 불러오기'))
                  : const CircularProgressIndicator(),
            )
          : SeaBackdrop(child: RefreshIndicator(onRefresh: _load, child: _body(context, summary))),
      bottomNavigationBar: summary?.statusAt(widget.now()) == RoomStatus.active
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: SkinPrimaryButton(
                  color: JdColors.together,
                  onPressed: _busy ? null : _openCheckIn,
                  icon: Icons.photo_camera_outlined,
                  label: '오늘 인증하기',
                ),
              ),
            )
          : null,
      ),
    );
  }

  Widget _body(BuildContext context, RoomSummary s) {
    final now = widget.now();
    final status = s.statusAt(now);
    final me = _members.where((m) => m.isMe).firstOrNull;
    final showChecks = status != RoomStatus.recruiting;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        if (JdColors.ocean) ...[const SeaWaves(), const SizedBox(height: 12)],
        Text(roomStatusTitle(status),
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
        const SizedBox(height: 4),
        Text(_statusDetail(s, status), style: TextStyle(fontSize: 14, color: JdColors.subtle)),
        const SizedBox(height: 18),
        if (_chatOpen(s)) ...[
          _ChatEntry(memberCount: _members.length, unread: _unread, onTap: _openChat),
          const SizedBox(height: 16),
        ],
        for (final invite in _invites)
          TogetherInviteCard(invite: invite, busy: _busy, onAnswer: (accept) => _answer(invite, accept)),
        if (status == RoomStatus.recruiting) _InviteCard(code: s.inviteCode, link: inviteLink(kIsWeb ? Uri.base : Uri.parse(webAppUrl), s.inviteCode)),
        if (status == RoomStatus.active || status == RoomStatus.finished) _ProgressCard(summary: s, feed: _feed, now: now),
        if (status == RoomStatus.recruiting || status == RoomStatus.scheduled || status == RoomStatus.active)
          RoomPlaceCard(place: _place, isHost: s.isHost, onEdit: _editPlace),
        if (showChecks) ...[
          const SizedBox(height: 24),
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
          if (_feed.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('아직 인증이 없어요. 첫 인증을 올려 보세요!', style: TextStyle(color: JdColors.faint)),
            ),
          for (final item in _feed)
            FeedCard(
              key: ValueKey(item.key),
              item: item,
              avatarIndex: _avatarIndexOf(item),
              onReact: (r) => _react(item, r),
            ),
        ],
        if (_mine.isNotEmpty) ...[
          const SizedBox(height: 24),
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
        const SizedBox(height: 24),
        Row(
          children: [
            Text('참가자 ${_members.length}명', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const Spacer(),
            if (showChecks) Text('${s.days}일 인증', style: TextStyle(fontSize: 12, color: JdColors.faint)),
          ],
        ),
        const SizedBox(height: 8),
        for (final (i, m) in _members.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                if (m.isMe && ProfilePhotos.instance != null)
                  _MyRoomAvatar(roomId: widget.roomId, member: m, index: i)
                else
                  FriendAvatar(name: m.nickname, index: i, size: 44, roomId: widget.roomId, nicknameNo: m.nicknameNo),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${m.displayName}${m.isMe ? ' (나)' : ''}', style: const TextStyle(fontSize: 15)),
                      Text(
                        '${m.isHost ? '방장' : '참가자'}${showChecks ? ' · 인증 ${m.checkins}회' : ''}',
                        style: TextStyle(fontSize: 12, color: JdColors.faint),
                      ),
                    ],
                  ),
                ),
                if (showChecks && s.days > 7)
                  Text('${m.checkins} / ${s.days}',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: JdColors.togetherText))
                else if (showChecks)
                  for (var d = 0; d < s.days; d++) ...[
                    SizedBox(width: s.days > 3 ? 3 : 6),
                    CheckSquare(checked: d < m.checkins, color: JdColors.togetherFill, size: s.days > 3 ? 18 : 30),
                  ],
              ],
            ),
          ),
        const SizedBox(height: 16),
        if (status == RoomStatus.recruiting && s.isHost)
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: JdColors.together),
            onPressed: _busy || _members.length < 2 ? null : _confirmStart,
            child: Text(_members.length < 2 ? '2명 이상 모이면 시작할 수 있어요' : '이 인원으로 시작 확정'),
          ),
        if (status == RoomStatus.finished && me != null)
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
        if (status != RoomStatus.finished && me != null)
          TextButton(
            onPressed: _busy ? null : _leave,
            child: Text('방 나가기', style: TextStyle(color: JdColors.subtle)),
          ),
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
          '2~4명이 모이면 방장이 시작을 확정해요. ${formatDateTime(s.recruitExpiresAt.toLocal())}까지 모집해요.',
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

/// 방 화면에서 단톡방으로 들어가는 줄.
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

class _ChatEntry extends StatelessWidget {
  const _ChatEntry({required this.memberCount, required this.onTap, this.unread = 0});

  final int memberCount;
  final int unread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: JdColors.cream,
      shape: JdShapes.card,
      child: InkWell(
        customBorder: JdShapes.card,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.forum_outlined, color: JdColors.together),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('단톡방', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    Text(
                        unread > 0
                            ? '새 메시지 $unread개'
                            : memberCount > 0
                                ? '방 친구 $memberCount명과 이야기 나누기'
                                : '방 친구들과 이야기 나누기',
                        style: TextStyle(
                            fontSize: 13,
                            color: unread > 0 ? Colors.red.shade700 : JdColors.subtle,
                            fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w400)),
                  ],
                ),
              ),
              if (unread > 0)
                Container(
                  key: const Key('chatUnread'),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  margin: const EdgeInsets.only(right: 4),
                  decoration: ShapeDecoration(color: Colors.red.shade700, shape: JdShapes.tag),
                  child: Text(unread > 99 ? '99+' : '$unread',
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              Icon(Icons.chevron_right, color: JdColors.faint),
            ],
          ),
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

/// 함께 진행도: 원형 그래프(쌓인 진행도 H / T)와 일차별로 몇 명이 인증했는지.
class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.summary, required this.feed, required this.now});

  final RoomSummary summary;
  final List<FeedItem> feed;
  final DateTime now;

  static DateTime _kstDay(DateTime t) {
    final k = t.toUtc().add(const Duration(hours: 9));
    return DateTime.utc(k.year, k.month, k.day);
  }

  @override
  Widget build(BuildContext context) {
    final s = summary;
    // 진행도는 공동 목표 기준: 목표를 채우면 100%
    final goal = s.goal ?? s.totalElements;
    final ratio = goal <= 0 ? 0.0 : (s.earned / goal).clamp(0.0, 1.0).toDouble();
    final left = (goal - s.earned).clamp(0, goal);
    final members = s.activeCount;
    // 일차별 인증 인원 (시작일 기준, 한국 날짜)
    final start = s.startsAt == null ? null : _kstDay(s.startsAt!);
    final today = _kstDay(now);
    final days = s.days;
    final perDay = List.filled(days, 0);
    if (start != null) {
      for (final f in feed) {
        final d = DateTime.utc(f.date.year, f.date.month, f.date.day).difference(start).inDays;
        if (d >= 0 && d < days) perDay[d]++;
      }
    }
    final todayIndex = start == null ? -1 : today.difference(start).inDays;

    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('함께 진행도',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: JdColors.ocean ? JdColors.woodText : JdColors.togetherText)),
              const Spacer(),
              Text('목표 $goal회', style: TextStyle(fontSize: 13, color: JdColors.subtle)),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              if (JdColors.ocean)
                SeaTank(value: ratio, label: '${(ratio * 100).round()}%', size: const Size(124, 108))
              else
              SizedBox(
                width: 112,
                height: 112,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: ratio),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, __) => CircularProgressIndicator(
                        value: v,
                        strokeWidth: 12,
                        strokeCap: StrokeCap.butt,
                        backgroundColor: JdColors.togetherEmpty,
                        color: JdColors.together,
                      ),
                    ),
                    Center(
                      child: Text('${(ratio * 100).round()}%',
                          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${s.earned} / $goal',
                        key: const Key('progressText'),
                        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, height: 1.1)),
                    const SizedBox(height: 6),
                    Text(
                      s.goalReachedAt != null || left == 0
                          ? '공동 목표 달성! 배지를 받았어요'
                          : '공동 목표까지 $left회 남았어요',
                      style: const TextStyle(fontSize: 14, color: Color(0xFF4A5056)),
                    ),
                    const SizedBox(height: 2),
                    Text('모두 매일 하면 ${s.totalElements}회까지 채울 수 있어요',
                        style: TextStyle(fontSize: 12, color: JdColors.faint)),
                  ],
                ),
              ),
            ],
          ),
          if (start != null && days > 7) ...[
            const SizedBox(height: 18),
            _DayGrid(perDay: perDay, members: members, todayIndex: todayIndex),
          ] else if (start != null) ...[
            const SizedBox(height: 18),
            Row(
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
          ],
          if (s.startCount != null && s.activeCount < s.startCount!)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('참가자가 나가서 목표를 조정했어요. 이미 쌓인 진행도는 그대로예요.',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
        ],
      ),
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
