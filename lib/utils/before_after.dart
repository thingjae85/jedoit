import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:image/image.dart' as img;

/// 전후 사진을 맞추는 틀의 비율 (피드 카드와 같다)
const alignAspect = 4 / 3;

/// 이보다 덜 달라졌으면 같은 사진을 다시 올린 것으로 본다.
const minChangePct = 3;

/// 사진을 [rect](원본 픽셀 좌표) 만큼 잘라 새 JPEG로 만든다. 범위를 벗어난 부분은 안으로 맞춘다.
Uint8List cropPhoto(Uint8List jpeg, Rect rect) {
  final decoded = img.decodeImage(jpeg);
  if (decoded == null) return jpeg;
  final x = rect.left.clamp(0, decoded.width - 1).round();
  final y = rect.top.clamp(0, decoded.height - 1).round();
  final w = rect.width.round().clamp(1, decoded.width - x);
  final h = rect.height.round().clamp(1, decoded.height - y);
  final cropped = img.copyCrop(decoded, x: x, y: y, width: w, height: h);
  cropped.exif = img.ExifData();
  return img.encodeJpg(cropped, quality: 85);
}

/// 틀([frameW]×[frameH])에 꽉 차게 가운데 맞춰 그린 사진([imageW]×[imageH])을
/// 확대 [scale], 이동 ([dx], [dy])만큼 옮겼을 때 틀에 보이는 원본 범위.
Rect visibleRect({
  required double imageW,
  required double imageH,
  required double frameW,
  required double frameH,
  double scale = 1,
  double dx = 0,
  double dy = 0,
}) {
  final cover = (frameW / imageW) > (frameH / imageH) ? frameW / imageW : frameH / imageH;
  final offX = (frameW - imageW * cover) / 2;
  final offY = (frameH - imageH * cover) / 2;
  double toImageX(double fx) => ((fx - dx) / scale - offX) / cover;
  double toImageY(double fy) => ((fy - dy) / scale - offY) / cover;
  return Rect.fromLTRB(toImageX(0), toImageY(0), toImageX(frameW), toImageY(frameH));
}

/// 두 사진이 얼마나 달라졌는지(0~100%). 둘 다 4:3 가운데로 잘라 32×24 칸으로 줄인 뒤
/// 밝기·색이 눈에 띄게 바뀐 칸의 비율을 센다. 같은 사진이면 0에 가깝다. 읽을 수 없으면 null.
int? changePercent(Uint8List before, Uint8List after) {
  final a = _cells(before);
  final b = _cells(after);
  if (a == null || b == null) return null;
  // 조명·노출로 전체 밝기가 달라진 만큼(최대 ±40)은 빼고 비교한다.
  // 칸별 밝기 차이의 가운데 값을 쓰면, 크게 바뀐 칸이 절반을 넘지 않는 한 그 칸들에 휘둘리지 않는다.
  final n = a.length ~/ 3;
  final diffs = [
    for (var i = 0; i < n; i++)
      ((b[i * 3] + b[i * 3 + 1] + b[i * 3 + 2]) - (a[i * 3] + a[i * 3 + 1] + a[i * 3 + 2])) / 3,
  ]..sort();
  final shift = diffs[n ~/ 2].clamp(-40.0, 40.0);
  var changed = 0;
  for (var i = 0; i < n; i++) {
    final d = ((a[i * 3] - b[i * 3] + shift).abs() +
            (a[i * 3 + 1] - b[i * 3 + 1] + shift).abs() +
            (a[i * 3 + 2] - b[i * 3 + 2] + shift).abs()) /
        3;
    if (d > 28) changed++;
  }
  return (changed * 100 / n).round();
}

const _cellsW = 32;
const _cellsH = 24;

List<double>? _cells(Uint8List jpeg) {
  final decoded = img.decodeImage(jpeg);
  if (decoded == null) return null;
  final image = img.bakeOrientation(decoded);
  // 가운데 4:3
  var w = image.width, h = image.height;
  if (w / h > alignAspect) {
    w = (h * alignAspect).round();
  } else {
    h = (w / alignAspect).round();
  }
  final crop = img.copyCrop(image, x: (image.width - w) ~/ 2, y: (image.height - h) ~/ 2, width: w, height: h);
  final small = img.copyResize(crop, width: _cellsW, height: _cellsH, interpolation: img.Interpolation.average);
  final out = <double>[];
  for (var y = 0; y < _cellsH; y++) {
    for (var x = 0; x < _cellsW; x++) {
      final p = small.getPixel(x, y);
      out.addAll([p.r.toDouble(), p.g.toDouble(), p.b.toDouble()]);
    }
  }
  return out;
}

/// [changePercent]를 isolate에서 돌릴 때 쓰는 한 덩어리 입력.
int? changePercentOf((Uint8List, Uint8List) pair) => changePercent(pair.$1, pair.$2);
