import 'package:flutter/foundation.dart';

import 'heavy_env_stub.dart' if (dart.library.io) 'heavy_env_io.dart';

/// 사진 풀기·줄이기·JPEG 만들기처럼 오래 걸리는 계산을 화면을 그리는 줄 밖(별도 isolate)에서 돌린다.
/// 그동안 화면은 멈추지 않고 계속 움직인다.
/// 웹은 isolate가 없어 그 자리에서 돌고, 위젯 테스트(가짜 시계)에서도 그 자리에서 돌린다.
Future<R> runHeavy<Q, R>(ComputeCallback<Q, R> callback, Q message) async {
  if (kIsWeb || runningFlutterTest) return callback(message);
  return compute(callback, message);
}
