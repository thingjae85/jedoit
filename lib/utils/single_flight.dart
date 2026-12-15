/// 같은 서버 요청이 동시에 여러 번 나가지 않게 한다.
/// 도는 중에 또 부르면 새로 보내지 않고, 끝난 뒤 딱 한 번만 더 해서 그 사이 바뀐 것도 놓치지 않는다.
class SingleFlight {
  SingleFlight(this._run);

  final Future<void> Function() _run;
  Future<void>? _current;
  bool _again = false;

  bool get running => _current != null;

  Future<void> call() {
    final current = _current;
    if (current != null) {
      _again = true;
      return current;
    }
    return _current = _loop();
  }

  Future<void> _loop() async {
    try {
      do {
        _again = false;
        await _run();
      } while (_again);
    } finally {
      _current = null;
    }
  }
}
