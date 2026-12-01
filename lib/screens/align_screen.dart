import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../theme.dart';
import '../utils/before_after.dart';

/// 같은 구도 맞추기: '후' 사진 위에 '전' 사진을 반투명하게 겹쳐 두고,
/// '후' 사진을 손가락으로 옮기고 키워 같은 자리에 맞춘다.
/// "이대로 쓰기"를 누르면 틀에 보이는 만큼 잘라 낸 JPEG를 돌려준다.
class AlignScreen extends StatefulWidget {
  const AlignScreen({super.key, required this.after, this.before, this.beforeUrl});

  final Uint8List after;
  final Uint8List? before;
  final String? beforeUrl;

  @override
  State<AlignScreen> createState() => _AlignScreenState();
}

class _AlignScreenState extends State<AlignScreen> {
  final _transform = TransformationController();
  double _ghost = 0.5;
  bool _busy = false;
  late final Size? _afterSize = () {
    final info = img.findDecoderForData(widget.after)?.startDecode(widget.after);
    return info == null ? null : Size(info.width.toDouble(), info.height.toDouble());
  }();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  Widget _beforeImage() {
    if (widget.before != null) return Image.memory(widget.before!, fit: BoxFit.cover, gaplessPlayback: true);
    if (widget.beforeUrl != null && widget.beforeUrl!.isNotEmpty) {
      return Image.network(widget.beforeUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox());
    }
    return const SizedBox();
  }

  Future<void> _done(Size frame, {bool aligned = true}) async {
    final size = _afterSize;
    if (size == null) {
      Navigator.of(context).pop(widget.after);
      return;
    }
    setState(() => _busy = true);
    // 화면이 멈춘 것처럼 보이지 않게 한 프레임 쉬고 자른다.
    await Future<void>.delayed(const Duration(milliseconds: 16));
    final m = _transform.value;
    final t = m.getTranslation();
    final rect = visibleRect(
      imageW: size.width,
      imageH: size.height,
      frameW: frame.width,
      frameH: frame.height,
      scale: aligned ? m.getMaxScaleOnAxis() : 1,
      dx: aligned ? t.x : 0,
      dy: aligned ? t.y : 0,
    );
    final out = cropPhoto(widget.after, rect);
    if (mounted) Navigator.of(context).pop(out);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('같은 구도 맞추기')),
      body: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth.clamp(0.0, 520.0) - 32;
        final frame = Size(w, w / alignAspect);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text('흐리게 보이는 전 사진에 맞춰 후 사진을 손가락으로 옮기고 키워 보세요. 같은 자리에서 보면 달라진 게 한눈에 보여요.',
                style: TextStyle(fontSize: 14, color: JdColors.subtle)),
            const SizedBox(height: 12),
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  key: const Key('alignFrame'),
                  width: frame.width,
                  height: frame.height,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      InteractiveViewer(
                        transformationController: _transform,
                        minScale: 1,
                        maxScale: 4,
                        child: SizedBox(
                          width: frame.width,
                          height: frame.height,
                          child: Image.memory(widget.after, fit: BoxFit.cover, gaplessPlayback: true),
                        ),
                      ),
                      IgnorePointer(child: Opacity(opacity: _ghost, child: _beforeImage())),
                      IgnorePointer(child: CustomPaint(painter: _GridPainter())),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text('후', style: TextStyle(fontWeight: FontWeight.w800, color: JdColors.subtle)),
                Expanded(
                  child: Slider(
                    key: const Key('ghostSlider'),
                    value: _ghost,
                    onChanged: (v) => setState(() => _ghost = v),
                  ),
                ),
                Text('전', style: TextStyle(fontWeight: FontWeight.w800, color: JdColors.subtle)),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: JdColors.together),
              onPressed: _busy ? null : () => _done(frame),
              child: Text(_busy ? '맞추는 중...' : '이대로 쓰기'),
            ),
            TextButton(
              onPressed: _busy ? null : () => _done(frame, aligned: false),
              child: Text('맞추지 않고 쓰기', style: TextStyle(color: JdColors.subtle)),
            ),
          ],
        );
      }),
    );
  }
}

/// 구도를 맞추기 쉽게 3×3 보조선
class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white70
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(Offset(size.width * i / 3, 0), Offset(size.width * i / 3, size.height), p);
      canvas.drawLine(Offset(0, size.height * i / 3), Offset(size.width, size.height * i / 3), p);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => false;
}
