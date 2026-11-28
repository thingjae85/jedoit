import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'pixel_ui.dart';
import 'skin.dart';

// ---------- 딸기우유 토끼 스킨 도트 그림 ----------

/// 딸기우유 스킨 그림. 한 글자가 한 칸이고, 점(.)은 비운다.
abstract final class BunnyArt {
  static const white = Color(0xFFFFFFFF);
  static const pink = Color(0xFFFABED0);
  static const line = Color(0xFF4A3440);
  static const nose = Color(0xFFE86082);
  static const ribbon = Color(0xFFE86294);
  static const ribbonLight = Color(0xFFFFCDDE);
  static const grass = Color(0xFF78C46E);
  static const grassLight = Color(0xFFAAD68C);

  /// 버튼 바탕(연분홍)과 글자(진분홍).
  static const button = Color(0xFFFFD6E6);
  static const buttonText = Color(0xFFA8336A);

  static const palette = {
    'W': white,
    'P': pink,
    'o': line,
    'n': nose,
    'R': ribbon,
    'k': ribbonLight,
    'g': Color(0xFF5A3A4A),
    'L': Color(0xFFFFFAF0),
    'l': Color(0xFFD6B4A0),
  };

  /// 서 있는 리본 토끼 앞모습. 오른쪽 귀 밑에 속이 빈 발레리본.
  static const stand = [
    '..ooo............ooo....',
    '.oWWWoo........ooWWWo...',
    '.oWWWWWo......oWWWWWo...',
    'oWWWWWWo......oWWWWWWo..',
    'oWWPPWWWo....oWWWPPWWo..',
    'oWWPPPWWo....oWWPPPWWo..',
    '.oWPPPWWo....oWWPPPWo...',
    '.oWWPPPWWo..oWWPPPWWo...',
    '.oWWPPPWWo..oWWPPPWWo...',
    '..oWWPPPWo..oRRRPWWRRR..',
    '..oWWPPPWWooRWPPRWRo..R.',
    '...ooWWWWWooRWWWWRo...R.',
    '...ooWWWWWWWWRWWRkR..R..',
    '..oWWWWWWWWWWWRRRWRRR...',
    '.oWWWWWWWWWWWWWRWWWRo...',
    '.oWWWWWWWWWWWWRWWWWWR...',
    'oWWWWWWWWWWWWWRWWWWWWR..',
    'oWWWWooWWWWWWRWooWWWWo..',
    'oWWWWooWWWWWWWWooWWWWo..',
    'oWWWWooWWWWWWWWooWWWWo..',
    'oWPPPWWWWWnnWWWWWPPPWo..',
    '.oWPPWWWWWWWWWWWWPPWo...',
    '.oWWWWWWWWWWWWWWWWWWo...',
    '..oWWWWWWWWWWWWWWWWo....',
    '...oooWWWWWWWWWWooo.....',
    '......oWWWWWWWWoo.......',
    '.....oWWWWWWWWWWWo......',
    '....oWWWoWWWWWoWWWo.....',
    '....oWWooWPPPWoWWWo.....',
    '.....oooWWPPPWWooo......',
    '......oWWWPPPWWWo.......',
    '......oWWWWWWWWWo.......',
    '.....oWWWWoooWWWoo......',
    '.....oWWWWo.oWWWWo......',
    '......oooo...oooo.......',
  ];

  /// 뛰기 전에 살짝 웅크린 모습.
  static const crouch = [
    '..ooo............ooo....',
    '.oWWWoo........ooWWWo...',
    '.oWWWWWo......oWWWWWo...',
    'oWWWWWWo......oWWWWWWo..',
    'oWWPPWWWo....oWWWPPWWo..',
    'oWWPPPWWo....oWWPPPWWo..',
    '.oWPPPWWo....oWWPPPWo...',
    '.oWWPPPWWo..oWWPPPWWo...',
    '.oWWPPPWWo..oWWPPPWWo...',
    '..oWWPPPWo..oRRRPWWRRR..',
    '..oWWPPPWWooRWPPRWRo..R.',
    '...ooWWWWWooRWWWWRo...R.',
    '...ooWWWWWWWWRWWRkR..R..',
    '..oWWWWWWWWWWWRRRWRRR...',
    '.oWWWWWWWWWWWWWRWWWRo...',
    '.oWWWWWWWWWWWWRWWWWWR...',
    'oWWWWWWWWWWWWWRWWWWWWR..',
    'oWWWWooWWWWWWRWooWWWWo..',
    'oWWWWooWWWWWWWWooWWWWo..',
    'oWWWWooWWWWWWWWooWWWWo..',
    'oWPPPWWWWWnnWWWWWPPPWo..',
    '.oWPPWWWWWWWWWWWWPPWo...',
    '.oWWWWWWWWWWWWWWWWWWo...',
    '..oWWWWWWWWWWWWWWWWo....',
    '...oooWWWWWWWWWWooo.....',
    '.....oWWWWWWWWWWWo......',
    '....oWWWoWWWWWoWWWo.....',
    '....oWWooWPPPWoWWWo.....',
    '.....oooWWPPPWWooo......',
    '......oWWWPPPWWWo.......',
    '.....oWWWWoooWWWoo......',
    '.....oWWWWo.oWWWWo......',
    '......oooo...oooo.......',
  ];

  /// 두 발로 뛰어오른 모습. 팔을 양옆으로 벌린다.
  static const jump = [
    '..ooo............ooo....',
    '.oWWWoo........ooWWWo...',
    '.oWWWWWo......oWWWWWo...',
    'oWWWWWWo......oWWWWWWo..',
    'oWWPPWWWo....oWWWPPWWo..',
    'oWWPPPWWo....oWWPPPWWo..',
    '.oWPPPWWo....oWWPPPWo...',
    '.oWWPPPWWo..oWWPPPWWo...',
    '.oWWPPPWWo..oWWPPPWWo...',
    '..oWWPPPWo..oRRRPWWRRR..',
    '..oWWPPPWWooRWPPRWRo..R.',
    '...ooWWWWWooRWWWWRo...R.',
    '...ooWWWWWWWWRWWRkR..R..',
    '..oWWWWWWWWWWWRRRWRRR...',
    '.oWWWWWWWWWWWWWRWWWRo...',
    '.oWWWWWWWWWWWWRWWWWWR...',
    'oWWWWWWWWWWWWWRWWWWWWR..',
    'oWWWWooWWWWWWRWooWWWWo..',
    'oWWWWooWWWWWWWWooWWWWo..',
    'oWWWWooWWWWWWWWooWWWWo..',
    'oWPPPWWWWWnnWWWWWPPPWo..',
    '.oWPPWWWWWWWWWWWWPPWo...',
    '.oWWWWWWWWWWWWWWWWWWo...',
    '..oWWWWWWWWWWWWWWWWo....',
    '...oooWWWWWWWWWWooo.....',
    '......oWWWWWWWWWo.......',
    '...oooWWWWWWWWWWWooo....',
    '..oWWWWWWWWWWWWWWWWWo...',
    '..oWWWWoWWPPPWWoWWWWo...',
    '...oooooWWPPPWWooooo....',
    '......oWWWWWWWWWo.......',
    '.......oWWWoWWWo........',
    '.......oWWWoWWWo........',
    '........ooo.ooo.........',
  ];

  /// 안경 쓰고 편지를 읽는 토끼 (빈 기록 그림).
  static const reader = [
    '..ooo............ooo....',
    '.oWWWoo........ooWWWo...',
    '.oWWWWWo......oWWWWWo...',
    'oWWWWWWo......oWWWWWWo..',
    'oWWPPWWWo....oWWWPPWWo..',
    'oWWPPPWWo....oWWPPPWWo..',
    '.oWPPPWWo....oWWPPPWo...',
    '.oWWPPPWWo..oWWPPPWWo...',
    '.oWWPPPWWo..oWWPPPWWo...',
    '..oWWPPPWo..oRRRPWWRRR..',
    '..oWWPPPWWooRWPPRWRo..R.',
    '...ooWWWWWooRWWWWRo...R.',
    '...ooWWWWWWWWRWWRkR..R..',
    '..oWWWWWWWWWWWRRRWRRR...',
    '.oWWWWWWWWWWWWWRWWWRo...',
    '.oWWWWWWWWWWWWRWWWWWR...',
    'oWWggggggWWWWggggggWWR..',
    'oWWgWooWggggggWooWgWWo..',
    'oWWgWooWgWWWWgWooWgWWo..',
    'oWWgWooWgWWWWgWooWgWWo..',
    'oWPggggggWnnWggggggPWo..',
    '.oWPPWWWWWWWWWWWWPPWo...',
    '.oWWWWWWWWWWWWWWWWWWo...',
    '..oWWWWWWWWWWWWWWWWo....',
    '...oooWWWWWWWWWWooo.....',
    '......oWWWWWWWWoo.......',
    '.....oLLLLLLLLLoWo......',
    '....ooLllllllLLooWo.....',
    '...oWoLLLLLLLLLoWoo.....',
    '...oWoLlllllLLLoWo......',
    '....ooLLLLLLLLLoo.......',
    '.....oooooooooooo.......',
    '.....oWWWWoooWWWoo......',
    '.....oWWWWo.oWWWWo......',
    '......oooo...oooo.......',
  ];

  /// 딸기 (홈 탭 아이콘, 병 앞 그림).
  static const strawberry = ['..G.G..', '.GGGGG.', 'rrrrrrr', 'ryrrryr', 'rrrrrrr', '.rryrr.', '..rrr..', '...r...'];

  /// 기포: 딸기 모양을 기포색 한 가지로.
  static const bubble = ['g.g', '.g.', 'RRR', 'RkR', '.R.'];

  /// 딸기우유병 (챌린지 탭 아이콘).
  static const bottle = [
    '..ccc..',
    '..CCC..',
    '..bWb..',
    '.bWWWb.',
    'bWWWWWb',
    'bMMMMMb',
    'bWWWWWb',
    'bMrrMMb',
    'bMMMMMb',
    '.bbbbb.',
  ];

  /// 속이 빈 발레리본 (기록 탭 아이콘, 다 한 칸 도장).
  static const bow = [
    '.RRR...RRR.',
    'R...R.R...R',
    'R....R....R',
    '.R..RkR..R.',
    '..RRR.RRR..',
    '...R...R...',
    '..R.....R..',
    '..R.....R..',
  ];

  /// 토끼 얼굴 (마이 탭 아이콘).
  static const face = [
    '.o.....o.',
    'oWo...oWo',
    'oPo...oPo',
    'oPWoooWPo',
    'oWWWWWWWo',
    'oWoWWWoWo',
    'oPWWnWWPo',
    '.oWWWWWo.',
    '..ooooo..',
  ];

  /// 버튼 위에 걸친 앞발.
  static const paw = ['.oo.', 'oWWo', 'oWWo'];

  static const strawberryPalette = {
    'G': Color(0xFF6BBF6A),
    'r': Color(0xFFEC5A78),
    'y': Color(0xFFFFDC96),
  };

  static const bowPalette = {'R': ribbon, 'k': ribbonLight};

  static Map<String, Color> tabPalette(bool on) => on
      ? const {
          'G': Color(0xFF4FA35A),
          'r': Color(0xFFE84D6E),
          'y': Color(0xFFFFDC96),
          'c': Color(0xFFE2649A),
          'C': Color(0xFFB0386A),
          'b': Color(0xFFB0386A),
          'W': Colors.white,
          'M': Color(0xFFFFC2D8),
          'R': Color(0xFFD9467F),
          'k': Color(0xFFFFCDDE),
          'o': Color(0xFF4A3440),
          'P': Color(0xFFF7A9C4),
          'n': Color(0xFFE86082),
        }
      : const {
          'G': Color(0xFFA6CBA6),
          'r': Color(0xFFE9A2B2),
          'y': Color(0xFFFFF0D2),
          'c': Color(0xFFEBB5CB),
          'C': Color(0xFFC995AE),
          'b': Color(0xFFB98AA0),
          'W': Colors.white,
          'M': Color(0xFFFBE0EA),
          'R': Color(0xFFD99AB5),
          'k': Color(0xFFFBE6EE),
          'o': Color(0xFF8E7480),
          'P': Color(0xFFF6D3DF),
          'n': Color(0xFFE6A4B5),
        };
}

/// 리본 토끼 앞모습.
class BunnySprite extends StatelessWidget {
  const BunnySprite({super.key, this.rows = BunnyArt.stand, this.size = 48});
  final List<String> rows;

  /// 그림 높이.
  final double size;

  @override
  Widget build(BuildContext context) =>
      ExcludeSemantics(child: PixelGlyph(rows: rows, palette: BunnyArt.palette, size: size));
}

/// 아래 탭 아이콘 (홈 딸기, 챌린지 딸기우유, 기록 리본, 마이 토끼).
class BunnyTabIcon extends StatelessWidget {
  const BunnyTabIcon({super.key, required this.index, this.selected = false});
  final int index;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final rows = switch (index) {
      0 => BunnyArt.strawberry,
      1 => BunnyArt.bottle,
      2 => BunnyArt.bow,
      _ => BunnyArt.face,
    };
    return SizedBox(
      width: 30,
      height: 24,
      child: Center(child: PixelGlyph(rows: rows, palette: BunnyArt.tabPalette(selected), size: rows.length * 2.4)),
    );
  }
}

/// 다 한 칸에 찍는 속이 빈 리본 도장.
class BunnyBow extends StatelessWidget {
  const BunnyBow({super.key, this.size = 12});
  final double size;

  @override
  Widget build(BuildContext context) => PixelGlyph(rows: BunnyArt.bow, palette: BunnyArt.bowPalette, size: size);
}

/// 제목 아래 레이스 줄.
class BunnyLace extends StatelessWidget {
  const BunnyLace({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 7,
        width: double.infinity,
        child: CustomPaint(painter: _LacePainter(JdColors.edgeStrong)),
      );
}

class _LacePainter extends CustomPainter {
  _LacePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color.withValues(alpha: 0.8)
      ..isAntiAlias = false;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, 1.5), p);
    // 반원 물결 레이스: 칸마다 위가 넓고 아래가 좁은 띠, 가운데 구멍 하나.
    for (var x = 0.0; x < size.width; x += 10) {
      canvas.drawRect(Rect.fromLTWH(x + 1, 1.5, 8, 2), p);
      canvas.drawRect(Rect.fromLTWH(x + 3, 3.5, 4, 2), p);
      canvas.drawRect(Rect.fromLTWH(x + 4, 1.5, 2, 2), Paint()..color = const Color(0xFFFFF5F8));
    }
  }

  @override
  bool shouldRepaint(_LacePainter old) => old.color != color;
}

/// 딸기우유 스킨 바탕: 연분홍 그라데이션에 옅은 하트 도트.
class BunnyBackdropPainter extends CustomPainter {
  const BunnyBackdropPainter();

  static const _heart = ['.h.h.', 'hhhhh', 'hhhhh', '.hhh.', '..h..'];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFF5F8), Color(0xFFFFE6EF)],
        ).createShader(Offset.zero & size),
    );
    final p = Paint()
      ..color = const Color(0xFFFFD3E2).withValues(alpha: 0.7)
      ..isAntiAlias = false;
    final spots = [(0.07, 0.12), (0.91, 0.09), (0.88, 0.38), (0.06, 0.56), (0.92, 0.66), (0.8, 0.86), (0.13, 0.9)];
    for (var i = 0; i < spots.length; i++) {
      final c = Offset(size.width * spots[i].$1, size.height * spots[i].$2);
      final u = i.isOdd ? 2.5 : 2.0;
      for (var y = 0; y < _heart.length; y++) {
        for (var x = 0; x < _heart[y].length; x++) {
          if (_heart[y][x] == 'h') canvas.drawRect(Rect.fromLTWH(c.dx + x * u, c.dy + y * u, u, u), p);
        }
      }
    }
  }

  @override
  bool shouldRepaint(BunnyBackdropPainter old) => false;
}

// ---------- 딸기우유병 진행도 ----------

/// 병과 토끼가 서 있는 장면의 칸 배치. 한 칸은 [MilkBottle.unit] 픽셀.
abstract final class _Milk {
  static const gw = 72;
  static const gh = 78;
  static const ground = gh - 3;
  static const top = 10; // 뚜껑 맨 윗줄
  static const bottom = ground - 1; // 병 바닥 줄
  static const cx = 19; // 병 가운데 칸
  static const bunnyX = gw - 25;

  /// 줄마다 병 안쪽 반너비. 뚜껑 줄은 null.
  static double? half(int y) {
    final t = y - top;
    if (t < 4) return null;
    if (t < 13) return 6;
    if (t < 27) return 6 + (t - 13) * 7 / 14;
    var r = 13.0;
    if (y > bottom - 3) r -= y - (bottom - 3);
    return r;
  }

  static bool inside(int i, int y) {
    if (y < top + 4 || y > bottom) return false;
    final h = half(y)!;
    return (i + 0.5 - cx).abs() <= h;
  }

  /// 칸마다 병 안쪽이 시작하는 줄 (없으면 -1). 병 모양은 위가 좁고 아래가 넓어서 칸마다 한 덩어리다.
  static final List<int> colTop = [
    for (var i = 0; i < gw; i++)
      () {
        for (var y = top + 4; y <= bottom; y++) {
          if (inside(i, y)) return y;
        }
        return -1;
      }(),
  ];

  static final List<int> colBottom = [
    for (var i = 0; i < gw; i++)
      () {
        for (var y = bottom; y >= top + 4; y--) {
          if (inside(i, y)) return y;
        }
        return -1;
      }(),
  ];

  /// 병 테두리 칸.
  static final List<(int, int)> outline = [
    for (var y = top + 4; y <= bottom; y++)
      for (var i = 0; i < gw; i++)
        if (inside(i, y) && !(inside(i - 1, y) && inside(i + 1, y) && inside(i, y - 1) && inside(i, y + 1))) (i, y),
  ];
}

/// 딸기우유가 [value]만큼 차오르는 병. 토끼는 병 옆 풀밭에 서 있고, 다 차면 뚜껑이 퐁 날아가고 토끼가 뛴다.
/// 방의 함께 진행도에 쓴다.
class MilkBottle extends StatefulWidget {
  const MilkBottle({super.key, required this.value, required this.label, this.unit = 2, this.decorative = false});

  final double value;
  final String label;

  /// 한 칸 크기(픽셀). 그림 전체는 72×78칸.
  final double unit;

  /// 꾸밈 그림으로만 쓸 때. 읽어 주는 글을 붙이지 않고 뚜껑도 날리지 않는다.
  final bool decorative;

  Size get size => Size(_Milk.gw * unit, _Milk.gh * unit);

  @override
  State<MilkBottle> createState() => _MilkBottleState();
}

class _MilkBottleState extends State<MilkBottle> with SingleTickerProviderStateMixin, WaveClock {
  @override
  Widget build(BuildContext context) {
    final v = widget.value.clamp(0.0, 1.0).toDouble();
    final full = v >= 0.999;
    final u = widget.unit;
    final scene = SizedBox.fromSize(
      size: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 물결이 움직여도 주변 화면은 다시 그리지 않는다.
          Positioned.fill(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: phase,
                builder: (context, _) => CustomPaint(painter: _BottlePainter(t: phase.value, level: v, u: u)),
              ),
            ),
          ),
          Positioned.fill(child: _LidPop(full: full && !widget.decorative, u: u)),
          if (widget.label.isNotEmpty)
            Positioned(
              right: 2,
              top: 2,
              child: ExcludeSemantics(
                child: Text(widget.label,
                    style: gameText(size: 18, color: JdColors.woodText).copyWith(fontWeight: FontWeight.w800)),
              ),
            ),
        ],
      ),
    );
    if (widget.decorative) return ExcludeSemantics(child: scene);
    return Semantics(label: '함께 진행도 ${widget.label}', child: scene);
  }
}

class _BottlePainter extends CustomPainter {
  _BottlePainter({required this.t, required this.level, required this.u});
  final double t;
  final double level;
  final double u;

  static const glass = Color(0xFFFAFCFD);
  static const back = Color(0xFFFFE2EE);
  static const deep = [Color(0xFFFFD6E6), Color(0xFFFFD0E2), Color(0xFFFDCADE), Color(0xFFFBC4DA)];
  static const foam = Color(0xFFFFF4F9);
  static const edge = Color(0xFFC496AA);
  static const bandEdge = Color(0xFFF0A0BE);
  static const band = Color(0xFFFFFDFA);
  static const lidColor = Color(0xFFEC78A0);
  static const lidDeep = Color(0xFFC85A82);

  static final _milkText = TextPainter(
    text: const TextSpan(
      text: 'MILK',
      style: TextStyle(fontFamily: 'Silkscreen', fontWeight: FontWeight.w700, color: Color(0xFFE26092), height: 1),
    ),
    textDirection: TextDirection.ltr,
  );
  static double _milkSize = -1;

  // 칸마다 그리지 않고 같은 색이 이어지는 세로 줄을 색별로 모아 한 번에 그린다.
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..isAntiAlias = false;
    final batch = <Color, Path>{};
    void run(int x, int y0, int y1, Color c) {
      if (y1 <= y0) return;
      (batch[c] ??= Path()).addRect(Rect.fromLTRB(x * u, y0 * u, (x + 1) * u, y1 * u));
    }

    void dot(int x, int y, Color c) => run(x, y, y + 1, c);
    void flush() {
      for (final e in batch.entries) {
        canvas.drawPath(e.value, p..color = e.key);
      }
      batch.clear();
    }

    const gw = _Milk.gw;
    const gh = _Milk.gh;
    // 풀밭
    for (var i = 0; i < gw; i++) {
      run(i, _Milk.ground, _Milk.ground + 1, BunnyArt.grass);
      run(i, _Milk.ground + 1, gh, BunnyArt.grassLight);
      if (i % 3 == 0) dot(i, _Milk.ground - 1, BunnyArt.grass);
    }
    // 병 안: 빈 유리, 뒤 물결, 깊이에 따라 짙어지는 우유, 거품 한 줄
    const top = _Milk.top + 5;
    const bot = _Milk.bottom;
    final base = bot - (bot - top) * level;
    for (var i = 0; i < gw; i++) {
      final y0 = _Milk.colTop[i];
      if (y0 < 0) continue;
      final y1 = _Milk.colBottom[i] + 1;
      final b = math.max(y0, (base + 1.0 * math.sin(i * 0.35 - t + 2)).round() - 1);
      final s = math.max(y0, (base + 1.4 * math.sin(i * 0.3 + t)).round());
      final split = math.min(b, s);
      run(i, y0, math.min(split, y1), glass);
      if (b < s) run(i, b, math.min(s, y1), back);
      var y = s;
      while (y < y1) {
        final bandIndex = ((y - base) / 12).floor().clamp(0, 3);
        final end = bandIndex >= 3 ? y1 : math.min(y1, (base + (bandIndex + 1) * 12).ceil());
        run(i, y, math.max(end, y + 1), deep[bandIndex]);
        y = math.max(end, y + 1);
      }
      if (s >= y0 && s < y1 && level > 0) dot(i, s, foam);
    }
    flush();
    // 딸기 모양 기포가 올라온다
    for (final (bx, o) in const [(11, 0.0), (25, 2.3), (17, 4.1)]) {
      final prog = (t / (2 * math.pi) + o / 6) % 1;
      final by = (bot - 4 - prog * math.max(0, bot - 4 - base - 4)).round();
      if (by <= base + 3) continue;
      for (var y = 0; y < BunnyArt.bubble.length; y++) {
        final row = BunnyArt.bubble[y];
        for (var x = 0; x < row.length; x++) {
          if (row[x] == '.' || row[x] == 'k' || !_Milk.inside(bx + x, by + y)) continue;
          dot(bx + x, by + y, Colors.white);
        }
      }
    }
    // 유리 테두리와 반사광
    for (final (i, y) in _Milk.outline) {
      dot(i, y, edge);
    }
    const cx = _Milk.cx;
    const bt = _Milk.top;
    run(cx - 10, bt + 30, bot - 6, Colors.white);
    run(cx - 8, bt + 30, bt + 36, Colors.white);
    run(cx - 4, bt + 6, bt + 12, Colors.white);
    // MILK 띠
    const by0 = bt + 36;
    for (var y = by0; y < by0 + 9; y++) {
      for (var i = 0; i < gw; i++) {
        if (_Milk.inside(i, y) && _Milk.inside(i - 1, y) && _Milk.inside(i + 1, y)) {
          dot(i, y, y == by0 || y == by0 + 8 ? bandEdge : band);
        }
      }
    }
    // 앞에 붙은 딸기 그림
    for (var y = 0; y < BunnyArt.strawberry.length; y++) {
      final row = BunnyArt.strawberry[y];
      for (var x = 0; x < row.length; x++) {
        final c = BunnyArt.strawberryPalette[row[x]];
        if (c != null) dot(cx - 3 + x, bt + 48 + y, c);
      }
    }
    // 병목 리본
    for (var i = cx - 6; i < cx + 7; i++) {
      dot(i, bt + 8, BunnyArt.ribbon);
    }
    for (var y = 0; y < BunnyArt.bow.length; y++) {
      final row = BunnyArt.bow[y];
      for (var x = 0; x < row.length; x++) {
        final c = BunnyArt.bowPalette[row[x]];
        if (c != null) dot(cx + 2 + x, bt + 5 + y, c);
      }
    }
    // 토끼: 다 차면 두 발로 통통 뛴다
    final full = level >= 0.999;
    final lift = full ? (5 * math.sin(t * 2).abs()).round() : 0;
    final rows = !full ? BunnyArt.stand : (lift <= 1 ? BunnyArt.crouch : BunnyArt.jump);
    final top0 = _Milk.ground - rows.length - lift;
    for (var y = 0; y < rows.length; y++) {
      final row = rows[y];
      for (var x = 0; x < row.length; x++) {
        final c = BunnyArt.palette[row[x]];
        if (c != null) dot(_Milk.bunnyX + x, top0 + y, c);
      }
    }
    flush();
    // MILK 글자: 무료 도트 글꼴(Silkscreen)을 칸 크기에 맞춰 찍는다.
    final fontSize = 8 * u;
    if (_milkSize != fontSize) {
      _milkText.text = TextSpan(
        text: 'MILK',
        style: TextStyle(
            fontFamily: 'Silkscreen', fontWeight: FontWeight.w700, color: const Color(0xFFE26092), fontSize: fontSize, height: 1),
      );
      _milkText.layout();
      _milkSize = fontSize;
    }
    final tx = ((cx + 0.5) * u - _milkText.width / 2);
    final ty = (by0 + 4.5) * u - _milkText.height / 2;
    _milkText.paint(canvas, Offset((tx / u).round() * u, (ty / u).round() * u));
  }

  @override
  bool shouldRepaint(_BottlePainter old) => old.t != t || old.level != level || old.u != u;
}

/// 병뚜껑. 다 차면 흔들리다 퐁 날아가 풀밭에 떨어지고, 반짝이·하트·우유 방울이 튄다.
class _LidPop extends StatefulWidget {
  const _LidPop({required this.full, required this.u});
  final bool full;
  final double u;

  @override
  State<_LidPop> createState() => _LidPopState();
}

class _LidPopState extends State<_LidPop> with SingleTickerProviderStateMixin {
  static const _wobbleFrames = 15;
  static const _frames = 84;

  late final AnimationController _pop =
      AnimationController(vsync: this, duration: const Duration(milliseconds: _frames * 1000 ~/ 30));

  @override
  void initState() {
    super.initState();
    if (widget.full) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start(delay: const Duration(milliseconds: 400));
      });
    }
  }

  @override
  void didUpdateWidget(_LidPop old) {
    super.didUpdateWidget(old);
    if (widget.full && !old.full) _start();
    if (!widget.full && old.full) _pop.value = 0;
  }

  void _start({Duration delay = Duration.zero}) {
    final still = !SeaMotion.enabled || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (still) {
      _pop.value = 1;
      return;
    }
    Future.delayed(delay, () {
      if (mounted && widget.full && !_pop.isAnimating) _pop.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _pop,
          builder: (context, _) => CustomPaint(
            painter: _PopPainter(
              frame: widget.full ? _pop.value * _frames : -1,
              u: widget.u,
              wobbleFrames: _wobbleFrames,
              frames: _frames,
            ),
          ),
        ),
      );
}

class _Particle {
  _Particle(math.Random r)
      : vx = 0,
        vy = 0,
        kind = [0, 0, 1, 2, 3][r.nextInt(5)],
        size = 2.4 + r.nextDouble() * 2.6,
        life = 22 + r.nextDouble() * 12,
        spin = r.nextDouble() * 6 {
    final ang = -math.pi * (0.03 + r.nextDouble() * 0.94);
    final sp = 0.75 + r.nextDouble() * 0.85;
    vx = math.cos(ang) * sp;
    vy = math.sin(ang) * sp;
    color = switch (kind) {
      0 => const [Color(0xFFFFE278), Colors.white, Color(0xFFFFC8DC)][r.nextInt(3)],
      1 => Colors.white,
      2 => const Color(0xFFFF8CB4),
      _ => const Color(0xFFFAACC6),
    };
  }

  double vx;
  double vy;

  /// 0 별, 1 점, 2 하트, 3 우유 방울
  final int kind;
  final double size;
  final double life;
  final double spin;
  late final Color color;
}

class _PopPainter extends CustomPainter {
  _PopPainter({required this.frame, required this.u, required this.wobbleFrames, required this.frames});

  /// 지금 장면 번호. -1이면 뚜껑이 닫혀 있다.
  final double frame;
  final double u;
  final int wobbleFrames;
  final int frames;

  static final _rand = math.Random(3);
  static final List<_Particle> _parts = [for (var i = 0; i < 22; i++) _Particle(_rand)];
  static final List<(double, double, double)> _twinkles = [
    for (var i = 0; i < 10; i++) (_rand.nextDouble(), _rand.nextDouble() * 0.5, _rand.nextDouble() * 6),
  ];

  /// 날아가는 뚜껑의 칸 위치와 기울기(도). 장면마다 미리 계산해 둔다.
  static final List<(double, double, double)> _lid = () {
    final out = <(double, double, double)>[];
    var x = (_Milk.cx - 7).toDouble();
    var y = _Milk.top.toDouble();
    var a = 0.0;
    var vx = 0.62, vy = -2.1, va = -20.0;
    const gy = _Milk.ground - 4.0;
    for (var k = 0; k < 90; k++) {
      out.add((x, y, a));
      x += vx;
      y += vy;
      vy += 0.21;
      a += va;
      if (y >= gy) {
        y = gy;
        vy = -vy * 0.3;
        vx *= 0.4;
        va = 0;
        a = (a / 180).round() * 180;
        if (vy.abs() < 0.5) {
          vy = 0;
          vx = 0;
        }
      }
    }
    return out;
  }();

  void _drawLid(Canvas canvas, double x, double y, double angle) {
    final w = 14 * u;
    final h = 4 * u;
    canvas.save();
    canvas.translate(x * u + w / 2, y * u + h / 2);
    canvas.rotate(angle * math.pi / 180);
    final p = Paint()..isAntiAlias = angle % 90 != 0;
    canvas.drawRect(Rect.fromLTWH(-w / 2, -h / 2, w, 3 * u), p..color = _BottlePainter.lidColor);
    canvas.drawRect(Rect.fromLTWH(-w / 2, -h / 2 + 3 * u, w, u), p..color = _BottlePainter.lidDeep);
    canvas.drawRect(Rect.fromLTWH(-w / 2 + 2 * u, -h / 2 + u, 4 * u, u), p..color = const Color(0xFFFFBED6));
    canvas.restore();
  }

  static Path _star(Offset c, double r) {
    const k = 0.28;
    return Path()
      ..moveTo(c.dx, c.dy - r)
      ..lineTo(c.dx + r * k, c.dy - r * k)
      ..lineTo(c.dx + r, c.dy)
      ..lineTo(c.dx + r * k, c.dy + r * k)
      ..lineTo(c.dx, c.dy + r)
      ..lineTo(c.dx - r * k, c.dy + r * k)
      ..lineTo(c.dx - r, c.dy)
      ..lineTo(c.dx - r * k, c.dy - r * k)
      ..close();
  }

  static Path _heart(Offset c, double r) => Path()
    ..moveTo(c.dx, c.dy + r)
    ..cubicTo(c.dx - r * 1.6, c.dy - r * 0.1, c.dx - r * 0.6, c.dy - r * 1.3, c.dx, c.dy - r * 0.4)
    ..cubicTo(c.dx + r * 0.6, c.dy - r * 1.3, c.dx + r * 1.6, c.dy - r * 0.1, c.dx, c.dy + r)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final restX = (_Milk.cx - 7).toDouble();
    const restY = _Milk.top * 1.0;
    if (frame < 0) {
      _drawLid(canvas, restX, restY, 0);
      return;
    }
    final f = frame.floor();
    if (f < wobbleFrames) {
      // 뚜껑이 점점 세게 들썩인다
      final wob = math.sin(f * 2.4) * f * 0.06;
      _drawLid(canvas, restX + wob, restY - wob.abs() * 0.5, wob * 12);
      return;
    }
    final k = f - wobbleFrames;
    final lid = _lid[math.min(k, _lid.length - 1)];
    _drawLid(canvas, lid.$1, lid.$2, lid.$3);
    if (frame >= frames - 0.01) return;

    final mouth = Offset(_Milk.cx * u, (_Milk.top + 4) * u);
    final s = u / 2;
    final glow = Paint()..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final fill = Paint();
    void both(Path path, Color c, double a) {
      canvas.drawPath(path, glow..color = c.withValues(alpha: a * 0.6));
      canvas.drawPath(path, fill..color = c.withValues(alpha: a));
    }

    // 번쩍임과 퍼지는 고리
    if (k < 4) {
      final r = (20 + 10 * k) * s;
      canvas.drawCircle(mouth, r, glow..color = Colors.white.withValues(alpha: 0.6 * (1 - k / 4)));
    }
    if (k < 8) {
      final r = (k + 1) * 7.0 * s;
      canvas.drawOval(
        Rect.fromCenter(center: mouth, width: r * 2, height: r * 1.1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 * s
          ..color = Colors.white.withValues(alpha: 0.8 * (1 - k / 8)),
      );
    }
    for (final q in _parts) {
      if (k > q.life) continue;
      final a = (1 - k / q.life).clamp(0.0, 1.0);
      final c = mouth + Offset(q.vx * k * u, (q.vy * k + 0.037 * k * k) * u);
      final r = q.size * s * (q.kind == 0 ? 0.6 + 0.4 * math.sin(k * 0.5 + q.spin).abs() : 1);
      switch (q.kind) {
        case 0:
          both(_star(c, r * 1.6), q.color, a);
        case 1:
          both(Path()..addOval(Rect.fromCircle(center: c, radius: r * 0.45)), q.color, a);
        case 2:
          both(_heart(c, r * 0.9), q.color, a);
        default:
          both(Path()..addOval(Rect.fromCircle(center: c, radius: r * 0.6)), q.color, a);
      }
    }
    // 남아서 반짝이는 별
    if (k > 10) {
      final fade = ((frames - wobbleFrames - k) / 12).clamp(0.0, 1.0);
      for (final (tx, ty, ph) in _twinkles) {
        final sv = math.sin(k * 0.35 + ph).abs();
        both(_star(Offset(tx * size.width, ty * size.height), (2 + 5 * sv) * s), const Color(0xFFFFEC96),
            (0.35 + 0.65 * sv) * fade);
      }
    }
  }

  @override
  bool shouldRepaint(_PopPainter old) => old.frame != frame || old.u != u;
}

// ---------- 버튼과 작은 그림 ----------

/// 연분홍 버튼. 뒤에서 리본 토끼가 빼꼼 얼굴을 내밀고, 앞발을 버튼 위에 걸친다. 딸기우유 스킨의 핵심 버튼.
class BunnyButton extends StatefulWidget {
  const BunnyButton({super.key, required this.onPressed, required this.label, this.icon, this.height = 56});

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final double height;

  /// 버튼 위로 토끼 얼굴이 나오는 높이.
  static const peek = 34.0;

  @override
  State<BunnyButton> createState() => _BunnyButtonState();
}

class _BunnyButtonState extends State<BunnyButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.onPressed != null;
    const cell = 1.4;
    final press = _down && on ? 2.0 : 0.0;
    const lip = 4.0;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Color(0xFFEBA6C1), width: 1.5),
    );
    return Semantics(
      button: true,
      enabled: on,
      label: widget.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: on ? (_) => setState(() => _down = true) : null,
        onTapCancel: on ? () => setState(() => _down = false) : null,
        onTapUp: on ? (_) => setState(() => _down = false) : null,
        onTap: widget.onPressed,
        child: Opacity(
          opacity: on ? 1 : 0.5,
          child: SizedBox(
            height: widget.height + BunnyButton.peek,
            width: double.infinity,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // 버튼 뒤에 숨은 토끼 (머리만 보인다)
                Positioned(
                  right: 22,
                  top: press * 2,
                  child: ClipRect(
                    child: SizedBox(
                      width: 24 * cell,
                      height: BunnyButton.peek - 2,
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        maxHeight: BunnyArt.stand.length * cell,
                        child: BunnySprite(size: BunnyArt.stand.length * cell),
                      ),
                    ),
                  ),
                ),
                // 버튼 판: 아래 턱 위에 연분홍 판
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: widget.height,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(color: const Color(0xFFF2AECA), shape: shape),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: BunnyButton.peek + press,
                  height: widget.height - lip,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: shape,
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFFFE4EE), BunnyArt.button],
                      ),
                    ),
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.icon != null) ...[
                            Icon(widget.icon, size: 20, color: BunnyArt.buttonText),
                            const SizedBox(width: 8),
                          ],
                          Text(widget.label,
                              style: const TextStyle(
                                  fontFamily: kGameFont,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: BunnyArt.buttonText)),
                        ],
                      ),
                    ),
                  ),
                ),
                // 버튼 위에 걸친 앞발
                for (final dx in const [1.0, 18.0])
                  Positioned(
                    right: 22 + (24 - dx - 4) * cell,
                    top: BunnyButton.peek - 2 * cell + press,
                    child: const ExcludeSemantics(
                      child: PixelGlyph(rows: BunnyArt.paw, palette: BunnyArt.palette, size: 3 * cell * 1.3),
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

/// 판 아래쪽에 까는 풀밭 띠. 리본 토끼와 딸기가 있다.
class BunnyMeadow extends StatelessWidget {
  const BunnyMeadow({super.key, this.height = 52});
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 8,
                child: CustomPaint(painter: _GrassPainter()),
              ),
              Positioned(left: 18, bottom: 6, child: BunnySprite(size: height - 8)),
              const Positioned(
                  right: 26,
                  bottom: 6,
                  child: PixelGlyph(rows: BunnyArt.strawberry, palette: BunnyArt.strawberryPalette, size: 16)),
              const Positioned(
                  right: 52,
                  bottom: 6,
                  child: PixelGlyph(rows: BunnyArt.strawberry, palette: BunnyArt.strawberryPalette, size: 12)),
            ],
          ),
        ),
      );
}

class _GrassPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const u = 2.0;
    final p = Paint()..isAntiAlias = false;
    canvas.drawRect(Rect.fromLTWH(0, u, size.width, u), p..color = BunnyArt.grass);
    canvas.drawRect(Rect.fromLTRB(0, 2 * u, size.width, size.height), p..color = BunnyArt.grassLight);
    for (var x = 0.0; x < size.width; x += 3 * u) {
      canvas.drawRect(Rect.fromLTWH(x, 0, u, u), p..color = BunnyArt.grass);
    }
  }

  @override
  bool shouldRepaint(_GrassPainter old) => false;
}

// ---------- 스킨마다 바뀌는 그림 ----------

/// 제목 아래 꾸밈 줄: 바다는 물결, 딸기우유는 레이스.
class SkinWaves extends StatelessWidget {
  const SkinWaves({super.key});

  @override
  Widget build(BuildContext context) => JdColors.bunny ? const BunnyLace() : const SeaWaves();
}

/// 판 아래쪽 꾸밈 띠: 바다는 얕은 물, 딸기우유는 풀밭.
class SkinStrip extends StatelessWidget {
  const SkinStrip({super.key});

  @override
  Widget build(BuildContext context) => JdColors.bunny ? const BunnyMeadow() : const SeaStrip();
}

/// 빈 화면 그림: 바다는 작은 수조, 딸기우유는 반쯤 찬 병.
class SkinEmptyArt extends StatelessWidget {
  const SkinEmptyArt({super.key});

  @override
  Widget build(BuildContext context) => JdColors.bunny
      ? const MilkBottle(value: 0.6, label: '', unit: 1.5, decorative: true)
      : const SeaEmptyArt();
}

/// 빈 기록 그림: 바다는 안경 쓴 꽃게, 딸기우유는 안경 쓰고 편지를 읽는 토끼.
class SkinReaderArt extends StatelessWidget {
  const SkinReaderArt({super.key});

  @override
  Widget build(BuildContext context) =>
      JdColors.bunny ? const BunnySprite(rows: BunnyArt.reader, size: 96) : const SeaCrabReader();
}

/// 아래 탭 아이콘.
class SkinTabIcon extends StatelessWidget {
  const SkinTabIcon({super.key, required this.index, this.selected = false});
  final int index;
  final bool selected;

  @override
  Widget build(BuildContext context) => JdColors.bunny
      ? BunnyTabIcon(index: index, selected: selected)
      : SeaTabIcon(index: index, selected: selected);
}
