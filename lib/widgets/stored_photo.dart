import 'dart:convert';

import 'package:flutter/widgets.dart';

/// 기기에 글자(base64)로 저장해 둔 사진을 그림으로 바꿔 준다.
///
/// 화면을 다시 그릴 때마다 글자를 새로 풀면 매번 다른 바이트가 되어
/// 이미 풀어 둔 그림을 못 알아보고 사진 전체를 다시 푼다. 같은 글자에는
/// 같은 그림 공급자를 돌려줘서 한 번 푼 사진을 계속 다시 쓰게 한다.
abstract final class StoredPhotos {
  static const _keep = 48;
  static final _cache = <String, MemoryImage>{};

  static MemoryImage of(String base64Photo) {
    final hit = _cache.remove(base64Photo);
    if (hit != null) {
      _cache[base64Photo] = hit;
      return hit;
    }
    final image = MemoryImage(base64Decode(base64Photo));
    _cache[base64Photo] = image;
    if (_cache.length > _keep) _cache.remove(_cache.keys.first);
    return image;
  }
}

/// [StoredPhotos]로 푼 사진을 보여 주는 [Image].
class StoredPhoto extends StatelessWidget {
  const StoredPhoto(
    this.base64Photo, {
    super.key,
    this.width,
    this.height,
    this.fit,
    this.gaplessPlayback = false,
    this.errorBuilder,
  });

  final String base64Photo;
  final double? width;
  final double? height;
  final BoxFit? fit;
  final bool gaplessPlayback;
  final ImageErrorWidgetBuilder? errorBuilder;

  @override
  Widget build(BuildContext context) => Image(
        image: StoredPhotos.of(base64Photo),
        width: width,
        height: height,
        fit: fit,
        gaplessPlayback: gaplessPlayback,
        errorBuilder: errorBuilder,
      );
}
