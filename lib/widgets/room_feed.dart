import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../models/room.dart';
import '../theme.dart';
import 'jd_widgets.dart';

/// 방 피드의 인증 카드. 결과 사진·동영상, 전후 넘겨 보기, 가벼운 한 줄을 한 모양으로 보여 준다.
class FeedCard extends StatelessWidget {
  const FeedCard({super.key, required this.item, required this.avatarIndex, this.onReact});

  final FeedItem item;
  final int avatarIndex;

  /// 친구 인증에 응원 누르기. 내 인증이면 개수만 보여 준다.
  final void Function(Reaction reaction)? onReact;

  @override
  Widget build(BuildContext context) {
    final t = item.checkedAt.toLocal();
    final time = '${t.month}/${t.day} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: ShapeDecoration(color: JdColors.cream, shape: JdShapes.card),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              children: [
                FriendAvatar(name: item.nickname, index: avatarIndex, size: 34, nicknameNo: item.nicknameNo),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('${item.displayName}${item.isMe ? ' (나)' : ''}',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
                Text(time, style: TextStyle(fontSize: 12, color: JdColors.faint)),
              ],
            ),
          ),
          if (item.placeName != null || item.togetherWith.isNotEmpty) PlaceLine(item: item),
          if (item.isBeforeAfter)
            BeforeAfterSlider(item: item)
          else if (item.media == FeedMedia.video && item.mediaUrl != null)
            FeedVideo(url: item.mediaUrl!, sound: item.videoSound)
          else if (item.media == FeedMedia.photo && item.mediaUrl != null)
            AspectRatio(aspectRatio: 4 / 3, child: _NetImage(item.mediaUrl!))
          else if (item.media == FeedMedia.none)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(horizontal: 14),
              padding: const EdgeInsets.all(18),
              decoration: ShapeDecoration(color: JdColors.togetherTint, shape: JdShapes.soft),
              child: Row(
                children: [
                  Icon(Icons.check_circle, color: JdColors.together),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(item.note ?? '했어요',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          if (!item.isBeforeAfter && item.media != FeedMedia.none && (item.note ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Text(item.note!, style: const TextStyle(fontSize: 15)),
            ),
          if (item.mediaUrl == null && item.media != FeedMedia.none)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
              child: Text('사진을 삭제한 인증이에요', style: TextStyle(fontSize: 13, color: JdColors.faint)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
            child: Row(
              children: [
                for (final r in Reaction.values)
                  ReactionButton(
                    key: Key('reaction-${item.key}-${r.serverName}'),
                    reaction: r,
                    count: item.count(r),
                    pressed: item.mine(r),
                    onTap: item.isMe || onReact == null ? null : () => onReact!(r),
                  ),
                if (item.isMe && item.claps + item.fires > 0) ...[
                  const SizedBox(width: 4),
                  Text('친구들이 응원했어요', style: TextStyle(fontSize: 12, color: JdColors.faint)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// 👏 3 같은 응원 버튼. 누르면 살짝 튀어 오른다.
class ReactionButton extends StatefulWidget {
  const ReactionButton({super.key, required this.reaction, required this.count, required this.pressed, this.onTap});

  final Reaction reaction;
  final int count;
  final bool pressed;
  final VoidCallback? onTap;

  @override
  State<ReactionButton> createState() => _ReactionButtonState();
}

class _ReactionButtonState extends State<ReactionButton> with SingleTickerProviderStateMixin {
  late final _bounce = AnimationController(vsync: this, duration: const Duration(milliseconds: 260));

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.pressed;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: on ? JdColors.togetherChip : JdColors.panel,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10), side: BorderSide(color: on ? JdColors.together : JdColors.seamDark, width: 1.5)),
        child: InkWell(
          customBorder: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
          onTap: widget.onTap == null
              ? null
              : () {
                  _bounce.forward(from: 0);
                  widget.onTap!();
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ScaleTransition(
                  scale: TweenSequence([
                    TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.45), weight: 1),
                    TweenSequenceItem(tween: Tween(begin: 1.45, end: 1.0), weight: 1),
                  ]).animate(CurvedAnimation(parent: _bounce, curve: Curves.easeOut)),
                  child: Text(widget.reaction.emoji, style: const TextStyle(fontSize: 17)),
                ),
                if (widget.count > 0) ...[
                  const SizedBox(width: 5),
                  Text('${widget.count}',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: on ? JdColors.togetherText : JdColors.subtle)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 오늘의 콜라주: 오늘 인증한 친구들의 사진을 한 장처럼 모아 보여 준다.
class TodayCollage extends StatelessWidget {
  const TodayCollage({super.key, required this.items, required this.memberCount, required this.avatarIndexOf});

  final List<FeedItem> items;
  final int memberCount;
  final int Function(FeedItem) avatarIndexOf;

  @override
  Widget build(BuildContext context) {
    final done = items.length;
    final all = memberCount > 0 && done >= memberCount;
    final cols = done <= 1 ? 1 : 2;
    return Container(
      key: const Key('todayCollage'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(color: all ? JdColors.together : JdColors.cream, shape: JdShapes.card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            all ? '🎉 오늘 모두 인증 완료!' : '오늘 $memberCount명 중 $done명이 인증했어요',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: all ? Colors.white : JdColors.ink),
          ),
          const SizedBox(height: 2),
          Text(
            all ? '같은 날, 각자의 자리에서 함께 해냈어요' : '아직 안 한 친구를 기다리고 있어요',
            style: TextStyle(fontSize: 13, color: all ? Colors.white70 : JdColors.subtle),
          ),
          const SizedBox(height: 12),
          ClipPath(
            clipper: const ShapeBorderClipper(shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14)))),
            child: GridView.count(
              crossAxisCount: cols,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 3,
              crossAxisSpacing: 3,
              childAspectRatio: cols == 1 ? 4 / 3 : 1,
              children: [for (final item in items) _CollageTile(item: item, avatarIndex: avatarIndexOf(item))],
            ),
          ),
        ],
      ),
    );
  }
}

class _CollageTile extends StatelessWidget {
  const _CollageTile({required this.item, required this.avatarIndex});
  final FeedItem item;
  final int avatarIndex;

  @override
  Widget build(BuildContext context) {
    final Widget back;
    if (item.media == FeedMedia.photo && item.mediaUrl != null) {
      back = _NetImage(item.mediaUrl!);
    } else if (item.media == FeedMedia.video && item.mediaUrl != null) {
      back = const ColoredBox(
        color: Colors.black87,
        child: Center(child: Icon(Icons.play_circle_fill, color: Colors.white, size: 40)),
      );
    } else {
      back = ColoredBox(
        color: JdColors.avatars[avatarIndex % JdColors.avatars.length],
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              (item.note ?? '').isEmpty ? '✓ 했어요' : item.note!,
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        back,
        Positioned(
          left: 8,
          bottom: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: const ShapeDecoration(color: Colors.black54, shape: JdShapes.tag),
            child: Text(item.displayName,
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );
  }
}

/// 친구가 "같이 했어요"로 나를 태그한 인증. 수락하면 같은 사진으로 내 인증이 올라간다.
class TogetherInviteCard extends StatelessWidget {
  const TogetherInviteCard({super.key, required this.invite, required this.onAnswer, this.busy = false});

  final TogetherInvite invite;
  final void Function(bool accept) onAnswer;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final url = invite.mediaUrl;
    return Container(
      key: Key('together-${invite.nickname}#${invite.nicknameNo}'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        color: JdColors.togetherTint,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: JdColors.together, width: 1.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.groups_rounded, color: JdColors.together),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${invite.displayName}님이 같이 했어요로 나를 불렀어요',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (invite.media == FeedMedia.photo && url != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(width: 72, height: 72, child: _NetImage(url)),
                ),
                const SizedBox(width: 10),
              ] else if (invite.media == FeedMedia.video) ...[
                Container(
                  width: 72,
                  height: 72,
                  decoration: ShapeDecoration(color: JdColors.panel, shape: JdShapes.soft),
                  child: Icon(Icons.videocam, color: JdColors.together),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  (invite.note ?? '').isEmpty ? '수락하면 이 인증으로 내 오늘 인증도 올라가요.' : '"${invite.note}"\n수락하면 이 인증으로 내 오늘 인증도 올라가요.',
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : () => onAnswer(false),
                  child: const Text('거절'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: JdColors.together),
                  onPressed: busy ? null : () => onAnswer(true),
                  child: const Text('함께한 활동 인증하기'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 장소 인증 줄: "헬스장에서 인증" 또는 같은 장소에서 함께 인증한 친구들
class PlaceLine extends StatelessWidget {
  const PlaceLine({super.key, required this.item});
  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final pals = item.togetherWith;
    final together = pals.isNotEmpty;
    final names = pals.length <= 2 ? pals.join(', ') : '${pals.take(2).join(', ')} 외 ${pals.length - 2}명';
    final text = together
        ? '$names${_withParticle(pals.length <= 2 ? pals.last : '명')} 같이 했어요${item.placeName == null ? '' : ' · ${item.placeName}'}'
        : '${item.placeName}에서 인증';
    return Container(
      key: const Key('placeLine'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: ShapeDecoration(
        color: together ? JdColors.together : JdColors.togetherTint,
        shape: JdShapes.soft,
      ),
      child: Row(
        children: [
          Icon(together ? Icons.groups_rounded : Icons.place_rounded,
              size: 18, color: together ? Colors.white : JdColors.together),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700, color: together ? Colors.white : JdColors.togetherText)),
          ),
        ],
      ),
    );
  }
}

/// '민지' → '민지와', '준호' → '준호와', '태준' → '태준과'
String _withParticle(String word) {
  if (word.isEmpty) return word;
  final c = word.runes.last;
  if (c < 0xAC00 || c > 0xD7A3) return '와';
  return (c - 0xAC00) % 28 == 0 ? '와' : '과';
}

/// 걸린 시간을 짧게: 42분, 1시간 5분, 3시간
String elapsedLabel(Duration d) {
  if (d.inMinutes < 1) return '1분 안에';
  if (d.inHours < 1) return '${d.inMinutes}분 만에';
  final m = d.inMinutes % 60;
  if (d.inHours >= 3 || m == 0) return '${d.inHours}시간 만에';
  return '${d.inHours}시간 $m분 만에';
}

/// 전후 인증: 가운데 막대를 밀어 전 사진에서 후 사진으로 바꿔 본다.
/// 아래에는 걸린 시간·변화량과 전·후 한 줄을 함께 보여 준다.
class BeforeAfterSlider extends StatefulWidget {
  const BeforeAfterSlider({super.key, required this.item});
  final FeedItem item;

  @override
  State<BeforeAfterSlider> createState() => _BeforeAfterSliderState();
}

class _BeforeAfterSliderState extends State<BeforeAfterSlider> {
  /// 막대 위치 (0 = 전부 후, 1 = 전부 전)
  double _split = 0.5;

  void _move(double dx, double width) => setState(() => _split = (dx / width).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final elapsed = item.elapsed;
    final tags = [
      if (elapsed != null) (Icons.timer_outlined, elapsedLabel(elapsed)),
      if (item.changePct != null) (Icons.auto_awesome, '변화 ${item.changePct}%'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 4 / 3,
          child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            final x = w * _split;
            return GestureDetector(
              key: const Key('beforeAfterSlider'),
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (d) => _move(d.localPosition.dx, w),
              onTapDown: (d) => _move(d.localPosition.dx, w),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _NetImage(item.mediaUrl!),
                  ClipRect(
                    clipper: _LeftClipper(_split),
                    child: _NetImage(item.beforeUrl!),
                  ),
                  Positioned(left: 12, top: 12, child: _SideTag('전', visible: _split > 0.12)),
                  Positioned(right: 12, top: 12, child: _SideTag('후', visible: _split < 0.88)),
                  Positioned(
                    left: x - 1.5,
                    top: 0,
                    bottom: 0,
                    child: Container(width: 3, color: Colors.white),
                  ),
                  Positioned(
                    left: x - 18,
                    top: box.maxHeight / 2 - 18,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 6)],
                      ),
                      child: Icon(Icons.compare_arrows, size: 22, color: JdColors.together),
                    ),
                  ),
                ],
              ),
            );
          }),
        ),
        if (tags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (icon, label) in tags)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: ShapeDecoration(color: JdColors.togetherChip, shape: JdShapes.tag),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 14, color: JdColors.togetherText),
                        const SizedBox(width: 4),
                        Text(label,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: JdColors.togetherText)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        for (final (label, note, key) in [
          ('전', item.beforeNote, 'beforeNote'),
          ('후', item.note, 'afterNote'),
        ])
          if ((note ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$label  ', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: JdColors.together)),
                  Expanded(child: Text(note!, key: Key(key), style: const TextStyle(fontSize: 15))),
                ],
              ),
            ),
      ],
    );
  }
}

/// 왼쪽부터 [fraction]만큼만 보이게 자른다.
class _LeftClipper extends CustomClipper<Rect> {
  const _LeftClipper(this.fraction);
  final double fraction;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_LeftClipper old) => old.fraction != fraction;
}

class _SideTag extends StatelessWidget {
  const _SideTag(this.label, {required this.visible});
  final String label;
  final bool visible;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 150),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: const ShapeDecoration(color: Colors.black54, shape: JdShapes.tag),
          child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        ),
      );
}

/// 5초 미만 동영상: 눌러서 재생하고 반복한다. 올린 사람이 소리를 켜 두었으면 소리와 함께,
/// 아니면 소리 없이 재생한다. 소리 있는 동영상은 오른쪽 아래 버튼으로 끄고 켤 수 있다.
class FeedVideo extends StatefulWidget {
  const FeedVideo({super.key, required this.url, this.sound = false});
  final String url;
  final bool sound;

  @override
  State<FeedVideo> createState() => _FeedVideoState();
}

class _FeedVideoState extends State<FeedVideo> {
  VideoPlayerController? _controller;
  bool _failed = false;
  late bool _muted = !widget.sound;

  Future<void> _toggleMute() async {
    setState(() => _muted = !_muted);
    await _controller?.setVolume(_muted ? 0 : 1);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    final c = _controller;
    if (c == null) {
      final created = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      setState(() => _controller = created);
      try {
        await created.initialize();
        await created.setVolume(_muted ? 0 : 1);
        await created.setLooping(true);
        await created.play();
      } catch (_) {
        if (mounted) setState(() => _failed = true);
      }
      if (mounted) setState(() {});
      return;
    }
    c.value.isPlaying ? await c.pause() : await c.play();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final ready = c != null && c.value.isInitialized;
    return GestureDetector(
      onTap: _failed ? null : _toggle,
      child: AspectRatio(
        aspectRatio: ready ? c.value.aspectRatio : 4 / 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (ready) VideoPlayer(c) else const ColoredBox(color: Colors.black87),
            if (!ready || !c.value.isPlaying)
              Center(
                child: _failed
                    ? const Text('동영상을 재생하지 못했어요', style: TextStyle(color: Colors.white))
                    : const Icon(Icons.play_circle_fill, color: Colors.white, size: 56),
              ),
            if (widget.sound)
              Positioned(
                right: 8,
                bottom: 8,
                child: IconButton.filledTonal(
                  tooltip: _muted ? '소리 켜기' : '소리 끄기',
                  onPressed: _toggleMute,
                  icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NetImage extends StatelessWidget {
  const _NetImage(this.url);
  final String url;

  /// 칸을 꽉 채우는(cover) 사진이 가로로 아주 긴 사진이어도 흐려지지 않을 만큼의 여유.
  static const _coverSlack = 2.5;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        // 사진은 보이는 칸 크기에 맞게 줄여서 푼다. 작은 칸(오늘 모아보기, 같이 했어요)에
        // 1280px 원본을 통째로 풀지 않아 메모리와 푸는 시간이 준다. 원본보다 키우지는 않는다.
        final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
        final w = box.hasBoundedWidth ? box.maxWidth : double.infinity;
        final h = box.hasBoundedHeight ? box.maxHeight : double.infinity;
        final need = [w, h * _coverSlack].where((v) => v.isFinite).fold<double>(0, (a, b) => a > b ? a : b);
        final cacheWidth = need > 0 ? (need * dpr).ceil() : null;
        return Image(
          image: ResizeImage.resizeIfNeeded(cacheWidth, null, NetworkImage(url)),
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => ColoredBox(
            color: JdColors.empty,
            child: Center(child: Icon(Icons.broken_image_outlined, color: JdColors.faint)),
          ),
        );
      });
}
