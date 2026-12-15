import 'package:flutter/widgets.dart';

/// 실시간 연결이 살아 있을 때 주기 확인을 몇 번에 한 번만 할지.
/// 실시간으로 놓친 것이 있어도 이 간격 안에는 따라잡는다.
const kLiveSafetyEvery = 6;

/// 이 화면이 지금 사람 눈에 보이는지: 앱이 앞에 있고, 다른 화면에 덮이지 않았고,
/// 숨은 탭(IndexedStack의 다른 칸)이 아닐 때 true.
/// 보이지 않는 화면에서는 주기 확인을 쉬어 서버 요청과 화면 다시 그리기를 줄인다.
bool isOnScreen(BuildContext context) {
  final app = WidgetsBinding.instance.lifecycleState;
  if (app != null && app != AppLifecycleState.resumed) return false;
  return TickerMode.valuesOf(context).enabled && Visibility.of(context);
}
