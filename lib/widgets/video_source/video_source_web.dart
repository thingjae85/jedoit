import 'dart:js_interop';
import 'dart:typed_data';

import 'package:video_player/video_player.dart';
import 'package:web/web.dart' as web;

/// 메모리에 있는 동영상을 브라우저가 재생할 수 있게 임시 주소(blob)로 만든다. [release]로 지운다.
class LocalVideoSource {
  LocalVideoSource._(this._url);
  final String _url;

  static Future<LocalVideoSource> open(Uint8List bytes, String ext) async {
    final type = ext == 'mov' ? 'video/quicktime' : 'video/mp4';
    final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: type));
    return LocalVideoSource._(web.URL.createObjectURL(blob));
  }

  VideoPlayerController controller() => VideoPlayerController.networkUrl(Uri.parse(_url));

  void release() => web.URL.revokeObjectURL(_url);
}
