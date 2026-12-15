import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jeoduit/widgets/stored_photo.dart';

void main() {
  test('같은 사진 글자는 다시 풀지 않고 같은 그림을 돌려준다', () {
    final a = base64Encode([1, 2, 3, 4]);
    final b = base64Encode([5, 6, 7, 8]);
    expect(identical(StoredPhotos.of(a), StoredPhotos.of(a)), isTrue);
    expect(StoredPhotos.of(a) == StoredPhotos.of(b), isFalse);
  });
}
