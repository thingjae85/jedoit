import 'dart:io';

/// `flutter test`로 돌 때 true. 가짜 시계에서는 isolate 결과가 오지 않아 그 자리에서 계산한다.
final bool runningFlutterTest = Platform.environment.containsKey('FLUTTER_TEST');
