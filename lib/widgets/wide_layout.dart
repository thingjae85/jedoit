import 'package:flutter/material.dart';

import '../theme.dart';

/// 이 너비부터는 넓은 화면(태블릿 가로·PC 브라우저)으로 보고
/// 아래 탭 대신 왼쪽 탭, 홈은 두 단으로 나눠 보여 준다.
const double kWideBreakpoint = 900;

/// 좁은 화면에서 앱 전체가 넘지 않는 너비. 휴대폰 화면 비율을 지킨다.
const double kPhoneMaxWidth = 640;

/// 넓은 화면에서 앱 전체가 넘지 않는 너비. 아주 큰 모니터에서도 한가운데 모인다.
const double kWideMaxWidth = 1200;

bool isWideLayout(BuildContext context) => MediaQuery.sizeOf(context).width >= kWideBreakpoint;

/// 앱 바깥(정해진 너비를 넘는 양옆)에 깔리는 색.
Color jdOuterBackdrop() => JdColors.ocean ? const Color(0xFFD3EAEF) : const Color(0xFFF2F3F5);

/// 앱 전체 틀. 좁은 화면은 휴대폰 너비, 넓은 화면은 더 넓게 쓰되 한가운데 모은다.
class JdAppFrame extends StatelessWidget {
  const JdAppFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wide = isWideLayout(context);
    return ColoredBox(
      color: jdOuterBackdrop(),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? kWideMaxWidth : kPhoneMaxWidth),
          child: child,
        ),
      ),
    );
  }
}

/// 한 화면의 내용을 [maxWidth]까지만 펼치고 가운데에 둔다.
/// 넓은 화면에서 글줄과 카드가 가로로 너무 길게 늘어나지 않게 한다.
class JdPageWidth extends StatelessWidget {
  const JdPageWidth({super.key, required this.child, this.maxWidth = kPhoneMaxWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth <= maxWidth) return child;
      return ColoredBox(
        color: jdOuterBackdrop(),
        child: Center(
          child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
        ),
      );
    });
  }
}

/// 홈에서 새로 여는 화면(방, 인증, 채팅, 꾸미기 등)은 넓은 화면에서도
/// 휴대폰 너비로 가운데에 연다. 각 화면을 고치지 않고 화면 전환에서 한 번에 처리한다.
class JdPageTransitionsBuilder extends PageTransitionsBuilder {
  const JdPageTransitionsBuilder();

  static const _platformDefault = PageTransitionsTheme();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _platformDefault.buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      route.isFirst ? child : JdPageWidth(child: child),
    );
  }
}
