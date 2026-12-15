import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../models/buddy.dart';
import '../models/room.dart';
import '../services/room_service.dart';
import '../services/share/share.dart';
import '../theme.dart';
import '../widgets/jd_widgets.dart';
import '../widgets/place_setup.dart';
import '../widgets/skin.dart';
import 'room_screen.dart' show inviteLink;

/// 함께 도전하기: 챌린지 만들기 또는 초대 코드로 참가하기. 성공하면 방 ID를 반환하며 닫힌다.
///
/// 만들기는 세 단계다 (활동 → 규칙 → 확인).
/// 1. 활동: 함께할 활동과 챌린지 이름.
/// 2. 규칙: 기간과 기록 방식. 세부 인증 설정은 접어 둔다.
/// 3. 확인: 실제로 만들 값을 요약 카드로 보여 주고, 방에서 쓸 닉네임을 확인한다. 여기서 만들기를 눌러야 방이 생긴다.
/// 만들면 초대 코드를 보여 주는 완료 화면이 나오고(단계에는 넣지 않는다), 거기서 방으로 들어간다.
/// 단계를 오가거나 세부 설정을 접었다 펴도 고른 값은 그대로다.
class RoomEntryScreen extends StatefulWidget {
  const RoomEntryScreen({
    super.key,
    required this.rooms,
    this.inviteCode,
    this.startJoin = false,
    this.restartFrom,
    this.nickname,
    this.buddyId,
  });

  final RoomService rooms;

  /// 초대 링크로 들어왔으면 참가 화면으로 시작한다.
  final String? inviteCode;

  /// 코드로 참가 화면으로 바로 연다.
  final bool startJoin;

  /// 끝난 방에서 "다시 하기"로 왔으면 그 방. 설정을 그대로 채워 두고 고칠 수 있게 한다.
  final RoomSummary? restartFrom;

  /// 처음부터 채워 둘 닉네임 (다시 하기에서는 지난 회차 닉네임).
  final String? nickname;

  /// 완료 화면에 나올 내 캐릭터. 없으면 첫 캐릭터.
  final String? buddyId;

  @override
  State<RoomEntryScreen> createState() => _RoomEntryScreenState();
}

/// 마지막으로 쓴 방 닉네임. 다음에 방을 만들거나 참가할 때 미리 채운다 (이 기기에만 저장).
const kRoomNicknameKey = 'jeoduit.roomNickname';

/// 활동별 화면 이름과 한 줄 설명.
extension on ChallengeKind {
  String get entryLabel => switch (this) {
        ChallengeKind.tidy => '공간 정리',
        ChallengeKind.reading => '독서',
        ChallengeKind.study => '공부',
        ChallengeKind.exercise => '운동',
        ChallengeKind.custom => '직접 만들기',
      };

  String get entryNote => switch (this) {
        ChallengeKind.tidy => '책상·서랍을 한 곳씩 함께 치워요',
        ChallengeKind.reading => '매일 조금씩 같이 읽어요',
        ChallengeKind.study => '정한 시간만큼 함께 집중해요',
        ChallengeKind.exercise => '몸을 움직이고 서로 응원해요',
        ChallengeKind.custom => '우리만의 약속을 직접 정해요',
      };

  /// 활동에 어울리는 기록 방식. 정리는 달라진 모습이 보이는 전후 비교, 나머지는 사진·영상.
  CheckinMode get suggestedMode => this == ChallengeKind.tidy ? CheckinMode.beforeAfter : CheckinMode.result;
}

/// 기록 방식 아이콘.
IconData _modeIcon(CheckinMode m) => switch (m) {
      CheckinMode.result => Icons.photo_camera_outlined,
      CheckinMode.beforeAfter => Icons.compare_outlined,
      CheckinMode.light => Icons.edit_note_rounded,
    };

/// 기간 빠른 선택. 그 밖의 기간은 '직접 설정'에서 1~60일로 고른다.
const _dayPresets = [3, 7, 14, 30];

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];
String _md(DateTime d) => '${d.month}월 ${d.day}일(${_weekdays[d.weekday - 1]})';

class _RoomEntryScreenState extends State<RoomEntryScreen> {
  final _nickname = TextEditingController();
  final _code = TextEditingController();
  final _title = TextEditingController(text: ChallengeKind.tidy.defaultTitle);
  late bool _joining = widget.inviteCode != null || widget.startJoin;
  InvitePreview? _preview;
  bool _previewMissing = false;
  bool _busy = false;
  String? _error;

  /// 만들기 단계: 0 활동, 1 규칙, 2 확인.
  int _step = 0;
  ChallengeKind _kind = ChallengeKind.tidy;
  CheckinMode _mode = ChallengeKind.tidy.suggestedMode;

  /// 사용자가 기록 방식을 직접 골랐으면 활동을 바꿔도 추천으로 되돌리지 않는다.
  bool _modeTouched = false;
  int _days = 3;

  /// 빠른 선택 대신 직접 설정을 열었는지.
  bool _customDays = false;
  bool _captureOnly = false;
  bool _detailsOpen = false;

  /// 세부 설정에서 켠 인증 장소. 방을 만든 뒤 바로 저장한다.
  PlaceChoice? _place;

  /// 닉네임 칸을 펼쳐 고치는 중인지. 저장된 닉네임이 없으면 처음부터 펼친다.
  bool _editNick = true;

  bool get _restart => widget.restartFrom != null;

  @override
  void initState() {
    super.initState();
    final prev = widget.restartFrom;
    if (prev != null) {
      _joining = false;
      _kind = prev.kind;
      _mode = prev.checkinMode;
      _modeTouched = true;
      _title.text = prev.title;
      _days = prev.days.clamp(minChallengeDays, maxChallengeDays);
      _customDays = !_dayPresets.contains(_days);
      // 활동·규칙은 지난 회차 그대로라 확인부터 보여 준다. 고치고 싶으면 뒤로 간다.
      _step = 2;
    }
    if (widget.nickname != null && widget.nickname!.trim().isNotEmpty) {
      _nickname.text = widget.nickname!.trim();
      _editNick = !_nickValid;
    } else {
      _loadSavedNickname();
    }
    if (widget.inviteCode != null) {
      _code.text = widget.inviteCode!;
      _loadPreview();
    }
  }

  Future<void> _loadSavedNickname() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(kRoomNicknameKey)?.trim();
      if (!mounted || saved == null || _nickname.text.isNotEmpty) return;
      setState(() {
        _nickname.text = saved;
        _editNick = !_nickValid;
      });
    } catch (_) {}
  }

  Future<void> _saveNickname(String nick) async {
    try {
      await (await SharedPreferences.getInstance()).setString(kRoomNicknameKey, nick);
    } catch (_) {}
  }

  @override
  void dispose() {
    _nickname.dispose();
    _code.dispose();
    _title.dispose();
    super.dispose();
  }

  bool get _nickValid {
    final n = _nickname.text.trim();
    return n.length >= 2 && n.length <= 10;
  }

  bool get _titleValid {
    final t = _title.text.trim();
    return t.length >= 2 && t.length <= 20;
  }

  String? get _nicknameError => _nickname.text.trim().isEmpty || _nickValid ? null : '닉네임은 2~10자로 정해 주세요';
  String? get _titleError => _title.text.trim().isEmpty || _titleValid ? null : '챌린지 이름은 2~20자로 정해 주세요';

  /// 다음·만들기 버튼을 못 누르는 이유. 누를 수 있으면 null.
  String? get _blockReason {
    if (_joining) {
      if (_code.text.trim().length != 8) return '초대 코드 8자리를 넣어 주세요';
      if (!_nickValid) return '방에서 쓸 닉네임을 2~10자로 적어 주세요';
      return null;
    }
    if (!_titleValid) {
      return _kind == ChallengeKind.custom && _title.text.trim().isEmpty
          ? '어떤 챌린지인지 이름을 적어 주세요'
          : '챌린지 이름을 2~20자로 적어 주세요';
    }
    if (_step == 2 && !_nickValid) return '방에서 쓸 닉네임을 2~10자로 적어 주세요';
    return null;
  }

  int get _goalPerPerson => (_days * 2 / 3).ceil();

  /// 슬라이더는 손가락이 조금만 움직여도 알려 주므로, 일수가 실제로 바뀔 때만 화면을 다시 그린다.
  void _setDays(int d) {
    final next = d.clamp(minChallengeDays, maxChallengeDays);
    if (next == _days) return;
    setState(() => _days = next);
  }

  void _pickKind(ChallengeKind k) {
    setState(() {
      _kind = k;
      // 추천 이름을 채운다. 직접 만들기는 비워 두고 적게 한다.
      _title.text = k.defaultTitle;
      if (!_modeTouched) _mode = k.suggestedMode;
    });
  }

  void _pickMode(CheckinMode m) => setState(() {
        _mode = m;
        _modeTouched = true;
      });

  Future<void> _loadPreview() async {
    try {
      final p = await widget.rooms.preview(_code.text.trim());
      if (!mounted) return;
      setState(() {
        _preview = p;
        _previewMissing = p == null;
      });
    } catch (_) {}
  }

  Future<void> _submit() async {
    // 두 번 눌러도 방이 하나만 생기게 한다.
    if (_busy || _blockReason != null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final nick = _nickname.text.trim();
    final title = _title.text.trim();
    try {
      final prev = widget.restartFrom;
      if (prev != null) {
        final id = await widget.rooms.restart(prev.id, nick, mode: _mode, kind: _kind, title: title, days: _days);
        unawaited(_saveNickname(nick));
        if (mounted) Navigator.of(context).pop(id);
        return;
      }
      if (_joining) {
        final id = await widget.rooms.join(_code.text.trim().toUpperCase(), nick);
        unawaited(_saveNickname(nick));
        if (mounted) Navigator.of(context).pop(id);
        return;
      }
      final id = await widget.rooms.create(nick,
          mode: _mode, kind: _kind, title: title, days: _days, captureOnly: _mode != CheckinMode.light && _captureOnly);
      unawaited(_saveNickname(nick));
      // 고른 인증 장소를 저장한다. 못 해도 방은 만들어졌으니 방 화면에서 다시 정할 수 있다.
      final pl = _place;
      var placeSaved = false;
      if (pl != null) {
        try {
          await widget.rooms.setPlace(id, name: pl.name, lat: pl.lat, lng: pl.lng, radius: pl.radius);
          placeSaved = true;
        } catch (_) {}
      }
      // 만든 방의 실제 초대 코드를 받아 온다. 못 받아도 방은 만들어졌으니 방 화면에서 볼 수 있다.
      String? code;
      try {
        code = (await widget.rooms.summary(id)).inviteCode;
      } catch (_) {}
      if (!mounted) return;
      // 완료 화면을 닫으면(방으로 가기·닫기·뒤로) 이 화면도 방 ID를 돌려주며 닫힌다.
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => _CreatedScreen(
          code: code,
          title: '$_days일 $title',
          rules: '${_mode.label} · 하루 한 번 · 1인당 $_goalPerPerson회'
              '${placeSaved ? ' · ${pl!.name} 근처에서 인증' : ''}',
          buddy: buddyById(widget.buddyId ?? kBuddies.first.id),
        ),
      ));
      if (mounted) Navigator.of(context).pop(id);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = roomErrorMessage(e);
      });
    }
  }

  void _switchToJoin(bool join) {
    if (_busy) return;
    setState(() {
      _joining = join;
      _error = null;
    });
  }

  /// 뒤로: 앞 단계로 (고른 값은 그대로), 첫 단계면 화면을 닫는다.
  void _back() {
    if (!_joining && _step > 0) {
      setState(() {
        _step -= 1;
        _error = null;
      });
      return;
    }
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final creating = !_joining;
    return PopScope(
      canPop: _joining || _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(tooltip: '뒤로', icon: const Icon(Icons.arrow_back_rounded), onPressed: _busy ? null : _back),
          title: Text(_restart ? '다시 하기' : (_joining ? '코드로 참가하기' : '함께 도전하기')),
          actions: [
            if (!_restart)
              TextButton(
                key: const Key('switchMode'),
                onPressed: () => _switchToJoin(!_joining),
                child: Text(_joining ? '새로 만들기' : '코드로 참가'),
              ),
            const SizedBox(width: 8),
          ],
          bottom: creating
              ? PreferredSize(preferredSize: const Size.fromHeight(34), child: _StepBar(step: _step))
              : null,
        ),
        body: SeaBackdrop(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  key: ValueKey(_joining ? 'join' : 'step-$_step'),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                  children: _joining
                      ? _joinChildren()
                      : switch (_step) { 0 => _activityChildren(), 1 => _ruleChildren(), _ => _confirmChildren() },
                ),
              ),
              // 키보드가 올라와도 버튼이 가려지지 않게 본문 안에 둔다.
              _bottomBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomBar() {
    final reason = _blockReason;
    final String label;
    final VoidCallback? onPressed;
    if (!_joining && _step < 2) {
      label = '다음';
      onPressed = reason == null ? () => setState(() => _step += 1) : null;
    } else {
      label = _restart ? '다시 하기' : (_joining ? '참가하기' : '챌린지 만들기');
      onPressed = reason == null && !_busy ? _submit : null;
    }
    return Material(
      color: JdColors.paper,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 13)),
                )
              else if (reason != null && !_busy)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(reason,
                      key: const Key('blockReason'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: JdColors.subtle)),
                ),
              if (JdColors.ocean)
                SeaTubeButton(onPressed: onPressed, label: _busy ? '만드는 중...' : label)
              else
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: _joining ? null : JdColors.together),
                  onPressed: onPressed,
                  child: _busy
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2.4, color: JdColors.faint)),
                            const SizedBox(width: 10),
                            Text(_joining ? '참가하는 중...' : '만드는 중...'),
                          ],
                        )
                      : Text(label),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ───────── 1단계: 함께할 활동 ─────────

  List<Widget> _activityChildren() {
    return [
      const _Heading(title: '우리 함께 무엇을 해볼까요?', note: '친구들과 매일 한 번씩 할 일을 골라요'),
      const SizedBox(height: 18),
      for (final k in ChallengeKind.values)
        _ChoiceRow(
          key: Key('kind-${k.name}'),
          icon: challengeIcon(k),
          title: k.entryLabel,
          note: k.entryNote,
          selected: k == _kind,
          onTap: _busy ? null : () => _pickKind(k),
        ),
      const SizedBox(height: 20),
      TextField(
        key: const Key('titleField'),
        controller: _title,
        enabled: !_busy,
        maxLength: 20,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: '챌린지 이름',
          hintText: _kind == ChallengeKind.custom ? '예: 물 2L 마시기' : null,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          helperText: _kind == ChallengeKind.custom ? '하루에 한 번 할 일을 적어 주세요' : '추천 이름이에요. 바꿔도 돼요',
          errorText: _titleError,
        ),
        onChanged: (_) => setState(() {}),
      ),
    ];
  }

  // ───────── 2단계: 규칙 ─────────

  List<Widget> _ruleChildren() {
    final start = dayOfToday();
    final end = start.add(Duration(days: _days - 1));
    final photoMode = _mode != CheckinMode.light;
    return [
      _Heading(
        title: '우리만의 규칙을 정해볼까요?',
        note: '${_kind.entryLabel} · ${_title.text.trim()}',
      ),
      const SizedBox(height: 24),

      // 기간
      const _Label('얼마나 함께할까요?'),
      const SizedBox(height: 10),
      ChipTheme(
        data: ChipTheme.of(context).copyWith(
          selectedColor: JdColors.togetherTint,
          secondaryLabelStyle: TextStyle(fontWeight: FontWeight.w700, color: JdColors.togetherText),
        ),
        child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final n in _dayPresets)
            ChoiceChip(
              key: Key('days-$n'),
              label: Text('$n일'),
              selected: !_customDays && _days == n,
              onSelected: _busy
                  ? null
                  : (_) => setState(() {
                        _customDays = false;
                        _days = n;
                      }),
            ),
          ChoiceChip(
            key: const Key('days-custom'),
            avatar: Icon(Icons.tune_rounded, size: 16, color: _customDays ? JdColors.togetherText : JdColors.subtle),
            label: const Text('직접 설정'),
            selected: _customDays,
            onSelected: _busy ? null : (_) => setState(() => _customDays = true),
          ),
        ],
      ),
      ),
      if (_customDays) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            IconButton.filledTonal(
              tooltip: '하루 줄이기',
              onPressed: _busy || _days <= minChallengeDays ? null : () => _setDays(_days - 1),
              icon: const Icon(Icons.remove_rounded),
            ),
            Expanded(
              child: Text('$_days일',
                  key: const Key('daysText'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: JdColors.ink)),
            ),
            IconButton.filledTonal(
              tooltip: '하루 늘리기',
              onPressed: _busy || _days >= maxChallengeDays ? null : () => _setDays(_days + 1),
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
        Slider(
          value: _days.toDouble(),
          min: minChallengeDays.toDouble(),
          max: maxChallengeDays.toDouble(),
          divisions: maxChallengeDays - minChallengeDays,
          activeColor: JdColors.together,
          label: '$_days일',
          onChanged: _busy ? null : (v) => _setDays(v.round()),
        ),
        Text('1일부터 60일까지 정할 수 있어요', style: TextStyle(fontSize: 12, color: JdColors.faint)),
      ],
      const SizedBox(height: 10),
      Row(
        children: [
          Icon(Icons.event_rounded, size: 16, color: JdColors.subtle),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _days == 1 ? '오늘 시작하면 ${_md(start)} 하루' : '오늘 시작하면 ${_md(start)} ~ ${_md(end)}',
              key: const Key('dateRange'),
              style: TextStyle(fontSize: 13, color: JdColors.subtle),
            ),
          ),
        ],
      ),
      const SizedBox(height: 28),

      // 기록 방식
      const _Label('어떻게 기록할까요?'),
      const SizedBox(height: 10),
      for (final m in CheckinMode.values)
        _ChoiceRow(
          key: Key('mode-${m.name}'),
          icon: _modeIcon(m),
          title: m.label,
          note: m.description,
          badge: m == _kind.suggestedMode ? '추천' : null,
          selected: m == _mode,
          onTap: _busy ? null : () => _pickMode(m),
        ),
      const SizedBox(height: 20),

      // 세부 인증 설정 (접힘). 바로 찍기는 사진을 받는 방식에만 있다.
      if (!_restart) ...[
        _DetailsToggle(open: _detailsOpen, onTap: () => setState(() => _detailsOpen = !_detailsOpen)),
        if (_detailsOpen && photoMode)
          SwitchListTile(
            key: const Key('captureOnly'),
            value: _captureOnly,
            onChanged: _busy ? null : (v) => setState(() => _captureOnly = v),
            title: const Text('바로 찍은 사진만 받기', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            subtitle: const Text('휴대폰에서는 앨범 대신 카메라로 그 자리에서 찍어요'),
            contentPadding: EdgeInsets.zero,
            activeThumbColor: JdColors.together,
          ),
        if (_detailsOpen) ...[
          SwitchListTile(
            key: const Key('placeOnly'),
            value: _place != null,
            onChanged: _busy ? null : (v) => v ? _pickPlace() : setState(() => _place = null),
            title: const Text('정한 장소에서만 인증', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            subtitle: Text(_place == null
                ? '헬스장·도서관처럼 정한 곳 근처에서만 인증해요. 지금 그곳에 없어도 검색이나 지도로 정할 수 있어요'
                : '${_place!.name} · ${_place!.radius}m 안'),
            contentPadding: EdgeInsets.zero,
            activeThumbColor: JdColors.together,
          ),
          if (_place != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('placeChange'),
                onPressed: _busy ? null : _pickPlace,
                icon: const Icon(Icons.edit_location_alt_outlined, size: 18),
                label: const Text('장소 바꾸기'),
              ),
            ),
        ],
      ],
    ];
  }

  Future<void> _pickPlace() async {
    final picked = await pickPlaceChoice(context, _place);
    if (mounted) setState(() => _place = picked);
  }

  // ───────── 3단계: 확인 ─────────

  List<Widget> _confirmChildren() {
    final start = dayOfToday();
    final end = start.add(Duration(days: _days - 1));
    final photoMode = _mode != CheckinMode.light;
    return [
      const _Heading(title: '이대로 함께 시작할까요?'),
      const SizedBox(height: 20),
      _Summary(
        icon: challengeIcon(_kind),
        title: _title.text.trim(),
        lines: [
          ('기간', _days == 1 ? '1일 · ${_md(start)}' : '$_days일\n${_md(start)} ~ ${_md(end)}'),
          ('인증 방식', photoMode && _captureOnly && !_restart ? '${_mode.label} · 바로 찍기' : _mode.label),
          if (_place != null && !_restart) ('인증 장소', '${_place!.name} · ${_place!.radius}m 안'),
          ('참여 인원', '1~4명'),
          ('인증 횟수', '하루 한 번'),
          ('개인 목표', '1인당 $_goalPerPerson회'),
        ],
        note: _restart ? '지난번 친구들이 함께 들어와 있어요' : '날짜는 오늘 시작할 때 기준이에요. 시작일은 친구가 모이면 정해요',
      ),
      const SizedBox(height: 28),
      const _Label('방에서 쓸 이름'),
      const SizedBox(height: 8),
      _nicknameEditor(),
    ];
  }

  /// 저장된 닉네임이 있으면 한 줄로 보여 주고, '바꾸기'를 누를 때만 입력 칸을 연다.
  Widget _nicknameEditor() {
    if (!_editNick && _nickValid) {
      return Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: JdColors.togetherTint,
            child: Icon(Icons.person_rounded, size: 18, color: JdColors.together),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: _nickname.text.trim(), style: const TextStyle(fontWeight: FontWeight.w700)),
                const TextSpan(text: '(으)로 참여해요'),
              ]),
              key: const Key('nickRow'),
              style: TextStyle(fontSize: 15, color: JdColors.ink),
            ),
          ),
          TextButton(
            key: const Key('editNick'),
            onPressed: _busy ? null : () => setState(() => _editNick = true),
            child: const Text('바꾸기'),
          ),
        ],
      );
    }
    return _nicknameField();
  }

  // ───────── 코드로 참가 ─────────

  List<Widget> _joinChildren() {
    final p = _preview;
    final open = p != null && p.openAt(DateTime.now());
    return [
      const _Heading(title: '초대 코드로 참가해요', note: '친구가 보낸 코드 8자리를 넣으면 어떤 챌린지인지 바로 보여요'),
      const SizedBox(height: 18),
      TextField(
        controller: _code,
        enabled: !_busy,
        maxLength: 8,
        textCapitalization: TextCapitalization.characters,
        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 4, color: JdColors.ink),
        decoration: const InputDecoration(labelText: '초대 코드', hintText: 'ABCD2345'),
        onChanged: (v) {
          setState(() {
            _preview = null;
            _previewMissing = false;
          });
          if (v.trim().length == 8) _loadPreview();
        },
      ),
      if (p != null || _previewMissing) ...[
        const SizedBox(height: 4),
        _Summary(lines: [
          if (p == null) ('챌린지', '초대 코드를 찾지 못했어요'),
          if (p != null && open) ('챌린지', p.title == null ? '모집 중인 방' : '${p.days}일 ${p.title}'),
          if (p != null && open) ('지금', '모집 중인 방이에요 · 지금 ${p.memberCount}명'),
          if (p != null && !open) ('챌린지', '모집이 끝난 방이에요'),
        ]),
      ],
      const SizedBox(height: 20),
      const _Label('방에서 쓸 이름'),
      const SizedBox(height: 8),
      _nicknameEditor(),
    ];
  }

  Widget _nicknameField() => TextField(
        controller: _nickname,
        enabled: !_busy,
        maxLength: 10,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: '이 방에서 쓸 닉네임',
          helperText: '방에는 Google 이름 대신 이 닉네임만 보여요',
          helperMaxLines: 2,
          errorText: _nicknameError,
        ),
        onChanged: (_) => setState(() {}),
      );
}

/// 오늘 0시 (기기 시간).
DateTime dayOfToday() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

/// 단계 표시: 활동 → 규칙 → 확인. 지난 단계와 지금 단계의 막대를 채운다.
class _StepBar extends StatelessWidget {
  const _StepBar({required this.step});
  final int step;

  static const _names = ['활동', '규칙', '확인'];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Row(
        children: [
          for (var i = 0; i < _names.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: i <= step ? JdColors.together : JdColors.paperDeep,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${i + 1} ${_names[i]}',
                    key: i == step ? const Key('stepText') : null,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: i == step ? FontWeight.w700 : FontWeight.w500,
                      color: i == step ? JdColors.togetherText : (i < step ? JdColors.subtle : JdColors.faint),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 화면 큰 제목과 한 줄 설명.
class _Heading extends StatelessWidget {
  const _Heading({required this.title, this.note});
  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: JdColors.ink)),
        if (note != null) ...[
          const SizedBox(height: 6),
          Text(note!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: JdColors.subtle)),
        ],
      ],
    );
  }
}

/// 섹션 이름.
class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: JdColors.ink));
}

/// 하나를 고르는 줄: 아이콘·제목·한 줄 설명·고름 표시. 고른 줄만 테마 색 바탕과 테두리.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    super.key,
    required this.icon,
    required this.title,
    required this.note,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final IconData icon;
  final String title;
  final String note;
  final bool selected;
  final VoidCallback? onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: selected ? JdColors.together : Colors.transparent, width: 1.5),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        selected: selected,
        button: true,
        inMutuallyExclusiveGroup: true,
        child: Material(
          color: selected ? JdColors.togetherTint : Colors.transparent,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: selected ? JdColors.cream : JdColors.paperDeep,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, size: 22, color: selected ? JdColors.together : JdColors.subtle),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(title,
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: JdColors.ink)),
                            ),
                            if (badge != null) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                    color: JdColors.togetherChip, borderRadius: BorderRadius.circular(6)),
                                child: Text(badge!,
                                    style: TextStyle(
                                        fontSize: 11, fontWeight: FontWeight.w700, color: JdColors.togetherText)),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(note, style: TextStyle(fontSize: 13, color: JdColors.subtle)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? JdColors.together : Colors.transparent,
                      border: Border.all(color: selected ? JdColors.together : JdColors.edgeStrong, width: 1.5),
                    ),
                    child: selected ? const Icon(Icons.check_rounded, size: 15, color: Colors.white) : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 세부 설정 접기·펼치기 줄.
class _DetailsToggle extends StatelessWidget {
  const _DetailsToggle({required this.open, required this.onTap});
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: const Key('details'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Icon(Icons.tune_rounded, size: 18, color: JdColors.subtle),
            const SizedBox(width: 8),
            Text('세부 설정', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: JdColors.ink)),
            const SizedBox(width: 6),
            Text('추천대로 정해 뒀어요', style: TextStyle(fontSize: 12, color: JdColors.faint)),
            const Spacer(),
            // 접혀 있으면 <, 펼치면 아래 화살표.
            Icon(open ? Icons.expand_more_rounded : Icons.chevron_left_rounded, color: JdColors.subtle),
          ],
        ),
      ),
    );
  }
}

/// 요약 카드: 고른 값이 바로 바뀌어 보이고, 이 값 그대로 만든다. [title]이 있으면 맨 위에 크게.
class _Summary extends StatelessWidget {
  const _Summary({required this.lines, this.title, this.icon, this.note});
  final List<(String, String)> lines;
  final String? title;
  final IconData? icon;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('summary'),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(color: JdColors.togetherTint, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Row(
              children: [
                if (icon != null) ...[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: JdColors.cream, borderRadius: BorderRadius.circular(12)),
                    child: Icon(icon, size: 22, color: JdColors.together),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(title!,
                      key: const Key('summaryTitle'),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: JdColors.ink)),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Divider(height: 1, color: JdColors.togetherChip),
            const SizedBox(height: 10),
          ],
          for (final (k, v) in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 76, child: Text(k, style: TextStyle(fontSize: 14, color: JdColors.subtle))),
                  Expanded(
                    child: Text(v, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: JdColors.ink)),
                  ),
                ],
              ),
            ),
          if (note != null) ...[
            const SizedBox(height: 8),
            Text(note!, style: TextStyle(fontSize: 12, color: JdColors.subtle)),
          ],
        ],
      ),
    );
  }
}

/// 만들기 완료: 캐릭터가 친구들 자리를 맡아 두고 기다린다. 실제 초대 코드를 복사·공유하고 방으로 들어간다.
/// 어떻게 닫아도 앞 화면이 만든 방 ID를 돌려주며 함께 닫힌다.
class _CreatedScreen extends StatelessWidget {
  const _CreatedScreen({
    required this.code,
    required this.title,
    required this.rules,
    required this.buddy,
  });

  final String? code;
  final String title;
  final String rules;
  final Buddy buddy;

  String get _link => inviteLink(Uri.base.hasScheme && Uri.base.scheme.startsWith('http') ? Uri.base : Uri.parse(webAppUrl), code!);

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: code!));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('초대 코드를 복사했어요')));
    }
  }

  Future<void> _share(BuildContext context) async {
    final text = '저두잇에서 "$title" 같이 해요! 초대 코드: $code';
    if (await shareText(title: '저두잇 챌린지 초대', text: text, url: _link)) return;
    // 공유 창이 없으면 링크를 복사해 둔다.
    await Clipboard.setData(ClipboardData(text: '$text\n$_link'));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('초대 링크를 복사했어요. 메신저에 붙여 넣어 보내 주세요')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          actions: [
            IconButton(
              tooltip: '닫기',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        body: SeaBackdrop(
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    children: [
                      _WaitingSeats(buddy: buddy),
                      const SizedBox(height: 20),
                      Text('함께할 준비가 됐어요!',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: JdColors.ink)),
                      const SizedBox(height: 8),
                      Text('${_subject(buddy.name)} 친구들 자리를 맡아 뒀어요.\n혼자서도 바로 시작할 수 있어요.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14, height: 1.5, color: JdColors.subtle)),
                      const SizedBox(height: 24),
                      Text(title,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: JdColors.ink)),
                      const SizedBox(height: 4),
                      Text(rules, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: JdColors.subtle)),
                      const SizedBox(height: 20),
                      if (code != null) ...[
                        Container(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                          decoration:
                              BoxDecoration(color: JdColors.togetherTint, borderRadius: BorderRadius.circular(18)),
                          child: Column(
                            children: [
                              Text('초대 코드', style: TextStyle(fontSize: 12, color: JdColors.togetherText)),
                              const SizedBox(height: 4),
                              SelectableText(code!,
                                  key: const Key('createdCode'),
                                  style: TextStyle(
                                      fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: 6, color: JdColors.ink)),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      key: const Key('copyCode'),
                                      onPressed: () => _copy(context),
                                      icon: const Icon(Icons.copy_rounded, size: 18),
                                      label: const Text('코드 복사'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      key: const Key('shareInvite'),
                                      onPressed: () => _share(context),
                                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                                      label: const Text('초대 보내기'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text('방에 들어가면 친구가 찍을 수 있는 QR도 있어요',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: JdColors.faint)),
                      ] else
                        Text('초대 코드는 방에 들어가면 볼 수 있어요',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: JdColors.subtle)),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const Key('goRoom'),
                      style: FilledButton.styleFrom(backgroundColor: JdColors.together),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('챌린지 방으로 가기'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 받침에 맞는 주격 조사: '곰돌이' → '곰돌이가'.
String _subject(String word) {
  if (word.isEmpty) return word;
  final c = word.runes.last;
  final hasBatchim = c >= 0xAC00 && c <= 0xD7A3 && (c - 0xAC00) % 28 != 0;
  return '$word${hasBatchim ? '이' : '가'}';
}

/// 네 자리 중 첫 자리에 내 캐릭터, 나머지는 친구를 기다리는 빈자리. 캐릭터는 원본 칸 크기의 정수배로 키운다.
class _WaitingSeats extends StatelessWidget {
  const _WaitingSeats({required this.buddy});
  final Buddy buddy;

  @override
  Widget build(BuildContext context) {
    Widget seat({Widget? child}) => Container(
          width: 72,
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: child == null ? Colors.transparent : JdColors.togetherTint,
            shape: BoxShape.circle,
            border: Border.all(color: child == null ? JdColors.edgeStrong : JdColors.together, width: 1.5),
          ),
          child: child ?? Icon(Icons.person_add_alt_rounded, size: 22, color: JdColors.edgeStrong),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              seat(
                child: Image.asset(buddy.asset,
                    width: 44, height: 46, filterQuality: FilterQuality.none, key: const Key('createdBuddy')),
              ),
              for (var i = 0; i < 3; i++) ...[const SizedBox(width: 10), seat()],
            ],
          ),
        ],
      ),
    );
  }
}
