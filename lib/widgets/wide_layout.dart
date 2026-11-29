import 'package:flutter/material.dart';

import '../theme.dart';
import 'pixel_ui.dart';
import 'skin.dart';

/// 넓은 화면(컴퓨터 브라우저, 아이패드) 배치.
///
/// 화면 폭이 [kWideBreakpoint] 이상이면 앱이 화면을 꽉 채우고, 왼쪽에 늘 보이는 탭 줄을 둔다.
/// 방·단톡방·인증처럼 홈 위에 여는 화면은 탭 줄 오른쪽 자리에서 열린다.
/// 그보다 좁으면 지금처럼 휴대폰 폭([kPhoneMaxWidth])으로 가운데 두고 아래 탭 줄을 쓴다.
const kWideBreakpoint = 700.0;
const kPhoneMaxWidth = 640.0;

/// 탭 줄 오른쪽에서 여는 화면의 폭. 이보다 넓은 자리에서는 가운데 둔다.
const kPageMaxWidth = 820.0;

/// 이 폭보다 넓으면 탭 줄에 이름을 아이콘 옆에 펼쳐 보여 준다.
const kExtendedSideBreakpoint = 1100.0;

/// 지금 그려지는 자리가 넓은 배치인지.
bool isWide(BoxConstraints c) => c.maxWidth >= kWideBreakpoint;

/// 앱 바깥 틀. 넓은 화면이면 화면을 꽉 채우고, 좁으면 휴대폰 폭으로 가운데 둔다.
/// 안쪽 MediaQuery 폭도 실제 앱 폭으로 맞춘다 (말풍선처럼 화면 폭 비율로 크기를 정하는 곳이 바깥 여백까지 세지 않게).
class AppFrame extends StatelessWidget {
  const AppFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.size.width >= kWideBreakpoint || media.size.width <= kPhoneMaxWidth) return child;
    return Center(
      child: SizedBox(
        width: kPhoneMaxWidth,
        child: MediaQuery(data: media.copyWith(size: Size(kPhoneMaxWidth, media.size.height)), child: child),
      ),
    );
  }
}

/// 탭 줄 오른쪽에서 여는 화면: 자리가 넓으면 [kPageMaxWidth] 폭으로 가운데 두고 양옆은 스킨 바탕으로 채운다.
class ContentPage extends StatelessWidget {
  const ContentPage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth <= kPageMaxWidth + 40) return child;
      final media = MediaQuery.of(context);
      return ColoredBox(
        color: JdColors.paperDeep,
        child: SeaBackdrop(
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.symmetric(vertical: BorderSide(color: JdColors.seam)),
              ),
              child: SizedBox(
                width: kPageMaxWidth,
                child: MediaQuery(
                  data: media.copyWith(size: Size(kPageMaxWidth, media.size.height)),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// 첫 화면이 아닌 페이지를 [ContentPage]로 감싸는 전환. 원래 전환 효과는 그대로 쓴다.
class _ContentPageTransitions extends PageTransitionsBuilder {
  const _ContentPageTransitions(this.inner);

  final PageTransitionsBuilder inner;

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    final page = route.isFirst ? child : ContentPage(child: child);
    return inner.buildTransitions(route, context, animation, secondaryAnimation, page);
  }
}

/// [theme]의 페이지 전환을 넓은 화면용으로 감싼다.
ThemeData withWidePages(ThemeData theme) {
  final base = theme.pageTransitionsTheme;
  return theme.copyWith(
    pageTransitionsTheme: PageTransitionsTheme(builders: {
      for (final p in TargetPlatform.values)
        p: _ContentPageTransitions(base.builders[p] ?? const ZoomPageTransitionsBuilder()),
    }),
  );
}

/// 넓은 화면의 왼쪽 탭 줄. 아래 탭 줄과 같은 아이콘·이름을 쓰고, 위에 앱 이름을 둔다.
/// 화면이 아주 넓으면 이름을 아이콘 옆에 펼친다.
class SideTabs extends StatelessWidget {
  const SideTabs({super.key, required this.bar, this.extended = false});

  final NavigationBar bar;
  final bool extended;

  @override
  Widget build(BuildContext context) {
    final nav = NavigationBarTheme.of(context);
    final selected = nav.labelTextStyle?.resolve({WidgetState.selected});
    final unselected = nav.labelTextStyle?.resolve(<WidgetState>{});
    return DecoratedBox(
      decoration: BoxDecoration(
        color: nav.backgroundColor,
        border: Border(right: BorderSide(color: JdColors.seam)),
      ),
      child: SafeArea(
        right: false,
        child: NavigationRail(
          selectedIndex: bar.selectedIndex,
          onDestinationSelected: bar.onDestinationSelected,
          extended: extended,
          minWidth: 88,
          minExtendedWidth: 212,
          labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
          backgroundColor: Colors.transparent,
          indicatorColor: nav.indicatorColor,
          indicatorShape: nav.indicatorShape,
          selectedLabelTextStyle: extended ? selected?.copyWith(fontSize: 15) : selected,
          unselectedLabelTextStyle: extended ? unselected?.copyWith(fontSize: 15, color: JdColors.subtle) : unselected,
          leading: Padding(
            padding: EdgeInsets.fromLTRB(extended ? 8 : 0, 18, 0, 22),
            child: SizedBox(
              width: extended ? 180 : null,
              child: Text('저두잇',
                  textAlign: extended ? TextAlign.start : TextAlign.center,
                  style: gameText(size: extended ? 24 : 17, height: 1.2)),
            ),
          ),
          destinations: [
            for (final d in bar.destinations.cast<NavigationDestination>())
              NavigationRailDestination(
                icon: d.icon,
                selectedIcon: d.selectedIcon,
                label: Text(d.label),
                padding: const EdgeInsets.symmetric(vertical: 4),
              ),
          ],
        ),
      ),
    );
  }
}

/// 홈 탭 목록에서 넓은 자리일 때 오른쪽 칸으로 넘기는 자리. 좁으면 [gap] 높이 빈칸이다.
class ColumnBreak extends StatelessWidget {
  const ColumnBreak({super.key, this.gap = 26});

  final double gap;

  @override
  Widget build(BuildContext context) => SizedBox(height: gap);
}

/// 홈 목록에서 두 칸일 때 왼쪽 칸 맨 아래로 옮기는 항목. 한 칸일 때는 제자리에 그대로 있다.
class LeftColumnItem extends StatelessWidget {
  const LeftColumnItem({super.key, required this.child, this.gap = 26});

  final Widget child;

  /// 왼쪽 칸으로 옮겼을 때 위 항목과의 간격.
  final double gap;

  @override
  Widget build(BuildContext context) => child;
}

/// 홈 목록. 자리가 [twoColumnWidth] 이상이면 [ColumnBreak]를 기준으로 두 칸으로 나눠 따로 스크롤하고,
/// 그보다 좁은 넓은 화면(아이패드 세로 등)은 한 칸을 [kPhoneMaxWidth] 폭으로 가운데 둔다.
class SplitList extends StatelessWidget {
  const SplitList({super.key, required this.padding, required this.children, this.twoColumnWidth = 860});

  final EdgeInsets padding;
  final List<Widget> children;
  final double twoColumnWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final at = children.indexWhere((w) => w is ColumnBreak);
      if (c.maxWidth < twoColumnWidth || at < 0) {
        final list = ListView(padding: padding, children: children);
        return c.maxWidth > kPhoneMaxWidth ? ReadableWidth(maxWidth: kPhoneMaxWidth, child: list) : list;
      }
      final moved = children.sublist(at + 1).whereType<LeftColumnItem>().toList();
      return ReadableWidth(
        maxWidth: 1280,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 11,
              child: ListView(padding: padding.copyWith(left: padding.left + 8, right: 14), children: [
                ...children.sublist(0, at),
                for (final w in moved) ...[SizedBox(height: w.gap), w.child],
              ]),
            ),
            Expanded(
              flex: 9,
              child: ListView(
                  padding: padding.copyWith(left: 14, right: padding.right + 8, top: padding.top + 32),
                  children: [for (final w in children.sublist(at + 1)) if (w is! LeftColumnItem) w]),
            ),
          ],
        ),
      );
    });
  }
}

/// 넓은 자리에서 한 줄 글·카드가 너무 길어지지 않게 가운데 [maxWidth] 폭으로 둔다.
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

/// 카드 목록. 자리가 넓으면 두 줄로 나란히 놓고, 좁으면 한 줄로 쌓는다.
class CardGrid extends StatelessWidget {
  const CardGrid({super.key, required this.children, this.gap = 10, this.twoColumnWidth = 620});

  final List<Widget> children;
  final double gap;
  final double twoColumnWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < twoColumnWidth || children.length < 2) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, w) in children.indexed) ...[if (i > 0) SizedBox(height: gap), w],
          ],
        );
      }
      final w = (c.maxWidth - gap) / 2;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final child in children) SizedBox(width: w, child: child)],
      );
    });
  }
}

/// 넓은 화면에서 탭 줄 오른쪽 자리를 맡는 작은 내비게이터.
/// 첫 화면은 [body]이고, 그 위에 여는 화면은 같은 자리에서 열려 탭 줄이 늘 보인다.
class ContentNavigator extends StatelessWidget {
  const ContentNavigator({super.key, required this.navigatorKey, required this.body});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    return _ContentBody(
      body: body,
      child: NavigatorPopHandler<Object?>(
        onPopWithResult: (_) => navigatorKey.currentState?.maybePop(),
        child: Navigator(
          key: navigatorKey,
          onGenerateRoute: (settings) => PageRouteBuilder<void>(
            settings: settings,
            pageBuilder: (c, a1, a2) => const _CurrentBody(),
            transitionDuration: Duration.zero,
          ),
        ),
      ),
    );
  }
}

class _ContentBody extends InheritedWidget {
  const _ContentBody({required this.body, required super.child});

  final Widget body;

  @override
  bool updateShouldNotify(_ContentBody old) => old.body != body;
}

class _CurrentBody extends StatelessWidget {
  const _CurrentBody();

  @override
  Widget build(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_ContentBody>()!.body;
}
