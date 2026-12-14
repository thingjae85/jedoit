/// 남은 시간을 mm:ss로 표시한다.
String formatDuration(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final m = (total ~/ 60).toString().padLeft(2, '0');
  final s = (total % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// yyyy.MM.dd HH:mm (기기 로컬 시각 기준)
String formatDateTime(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}.${two(t.month)}.${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// 한글은 글자마다 줄이 바뀔 수 있어서 "화이/팅"처럼 단어 중간이 끊긴다.
/// 글자 사이에 줄바꿈 금지 문자(U+2060)를 넣어 띄어쓰기에서만 줄이 바뀌게 한다.
/// 한 단어가 한 줄보다 길면 그때는 글자 단위로 끊긴다.
String keepWords(String text) {
  final out = StringBuffer();
  final chars = text.runes.toList();
  for (var i = 0; i < chars.length; i++) {
    out.writeCharCode(chars[i]);
    if (i + 1 < chars.length && !_isSpace(chars[i]) && !_isSpace(chars[i + 1])) {
      out.writeCharCode(0x2060);
    }
  }
  return out.toString();
}

bool _isSpace(int c) => c == 0x20 || c == 0x0A || c == 0x09 || c == 0x3000;
