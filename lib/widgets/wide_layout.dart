import 'package:flutter/material.dart';

import '../theme.dart';

/// 넓은 화면(컴퓨터 브라우저, 가로로 둔 태블릿) 배치.
///
/// 앱 전체는 [kWideBreakpoint]보다 좁으면 지금처럼 휴대폰 폭([kPhoneMaxWidth])으로 가운데 두고,
/// 그보다 넓으면 [kWideMaxWidth]까지 넓혀 홈은 왼쪽 탭 줄과 두 칸 배치로 보여 준다.
/// 홈 위에 여는 화면(방, 단톡방, 인증 등)은 넓은 화면에서도 휴대폰 폭 카드로 가운데 뜬다.
const kWideBreakpoint = 900.0;
const kPhoneMaxWidth = 640.0;
const kWideMaxWidth = 1240.0;

/// 화면 폭에 맞는 앱 최대 폭.
double appMaxWidth(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kWideBreakpoint ? kWideMaxWidth : kPhoneMaxWidth;

/// 지금 그려지는 자리가 넓은 배치인지.
bool isWide(BoxConstraints c) => c.maxWidth >= kWideBreakpoint;

/// 앱 바깥 틀: 최대 폭으로 가운데 두고, 안쪽 MediaQuery 폭도 그 폭으로 맞춘다
/// (말풍선처럼 화면 폭 비율로 크기를 정하는 곳이 바깥 여백까지 세지 않게).
class AppFrame extends StatelessWidget {
  const AppFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final max = appMaxWidth(context);
    final w = media.size.width < max ? media.size.width : max;
    return Center(
      child: SizedBox(
        width: w,
        child: MediaQuery(data: media.copyWith(size: Size(w, media.size.height)), child: child),
      ),
    );
  }
}

/// 넓은 화면에서 홈 위에 여는 화면을 휴대폰 폭 카드로 가운데 띄운다. 좁은 화면에서는 그대로 둔다.
class PhoneWidthPage extends StatelessWidget {
  const PhoneWidthPage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.size.width <= kPhoneMaxWidth) return child;
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          boxShadow: [BoxShadow(color: JdColors.ink.withValues(alpha: 0.12), blurRadius: 24, spreadRadius: 2)],
        ),
        child: SizedBox(
          width: kPhoneMaxWidth,
          child: MediaQuery(
            data: media.copyWith(size: Size(kPhoneMaxWidth, media.size.height)),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// 첫 화면(홈)이 아닌 모든 페이지를 [PhoneWidthPage]로 감싸는 전환. 원래 전환 효과는 그대로 쓴다.
class _PhoneWidthTransitions extends PageTransitionsBuilder {
  const _PhoneWidthTransitions(this.inner);

  final PageTransitionsBuilder inner;

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    final page = route.isFirst ? child : PhoneWidthPage(child: child);
    return inner.buildTransitions(route, context, animation, secondaryAnimation, page);
  }
}

/// [theme]의 페이지 전환을 넓은 화면용으로 감싼다.
ThemeData withWidePages(ThemeData theme) {
  final base = theme.pageTransitionsTheme;
  return theme.copyWith(
    pageTransitionsTheme: PageTransitionsTheme(builders: {
      for (final p in TargetPlatform.values)
        p: _PhoneWidthTransitions(base.builders[p] ?? const ZoomPageTransitionsBuilder()),
    }),
  );
}

/// 넓은 화면에서 아래 탭 줄 대신 왼쪽에 세우는 탭 줄. 아래 탭 줄과 같은 아이콘·이름을 쓴다.
class SideTabs extends StatelessWidget {
  const SideTabs({super.key, required this.bar});

  final NavigationBar bar;

  @override
  Widget build(BuildContext context) {
    final nav = NavigationBarTheme.of(context);
    return NavigationRail(
      selectedIndex: bar.selectedIndex,
      onDestinationSelected: bar.onDestinationSelected,
      labelType: NavigationRailLabelType.all,
      backgroundColor: nav.backgroundColor,
      indicatorColor: nav.indicatorColor,
      indicatorShape: nav.indicatorShape,
      groupAlignment: -0.85,
      minWidth: 88,
      selectedLabelTextStyle: nav.labelTextStyle?.resolve({WidgetState.selected}),
      unselectedLabelTextStyle: nav.labelTextStyle?.resolve(<WidgetState>{}),
      destinations: [
        for (final d in bar.destinations.cast<NavigationDestination>())
          NavigationRailDestination(
            icon: d.icon,
            selectedIcon: d.selectedIcon,
            label: Text(d.label),
            padding: const EdgeInsets.symmetric(vertical: 4),
          ),
      ],
    );
  }
}

/// 홈 탭 목록에서 넓은 화면일 때 오른쪽 칸으로 넘기는 자리. 좁은 화면에서는 [gap] 높이 빈칸이다.
class ColumnBreak extends StatelessWidget {
  const ColumnBreak({super.key, this.gap = 26});

  final double gap;

  @override
  Widget build(BuildContext context) => SizedBox(height: gap);
}

/// 세로 목록. 넓은 화면이면 [ColumnBreak]를 기준으로 왼쪽·오른쪽 두 칸으로 나눠 따로 스크롤한다.
class SplitList extends StatelessWidget {
  const SplitList({super.key, required this.padding, required this.children});

  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final at = children.indexWhere((w) => w is ColumnBreak);
      if (!isWide(c) || at < 0) return ListView(padding: padding, children: children);
      final left = children.sublist(0, at);
      final right = children.sublist(at + 1);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 11,
            child: ListView(padding: padding.copyWith(right: 14), children: left),
          ),
          Expanded(
            flex: 9,
            child: ListView(padding: padding.copyWith(left: 14, top: padding.top + 32), children: right),
          ),
        ],
      );
    });
  }
}

/// 넓은 화면에서 한 줄 글·카드가 너무 길어지지 않게 가운데 [maxWidth] 폭으로 둔다.
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({super.key, required this.child, this.maxWidth = 760});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}
