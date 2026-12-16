import 'dart:io';
import 'dart:typed_data';

import 'package:video_player/video_player.dart';

/// 메모리에 있는 동영상을 재생할 수 있게 임시 파일로 쓴다. [release]로 지운다.
class LocalVideoSource {
  LocalVideoSource._(this._file);
  final File _file;

  static int _seq = 0;

  static Future<LocalVideoSource> open(Uint8List bytes, String ext) async {
    final file = File('${Directory.systemTemp.path}/checkin_preview_${pid}_${_seq++}.$ext');
    await file.writeAsBytes(bytes, flush: true);
    return LocalVideoSource._(file);
  }

  VideoPlayerController controller() => VideoPlayerController.file(_file);

  void release() {
    _file.delete().ignore();
  }
}
