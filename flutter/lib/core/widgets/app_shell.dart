import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class AppShell extends StatefulWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin {
  StatefulNavigationShell get navigationShell => widget.navigationShell;
  late final slide = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 195), value: 1);
  double drag = 0;
  int direction = 1;
  @override
  void didUpdateWidget(AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final change =
        navigationShell.currentIndex - oldWidget.navigationShell.currentIndex;
    if (change != 0) {
      direction = change.sign;
      slide.forward(from: 0);
    }
  }

  @override
  void dispose() {
    slide.dispose();
    super.dispose();
  }

  void swipe(DragEndDetails details) {
    final speed = details.primaryVelocity ?? 0;
    if (drag.abs() < 54 && speed.abs() < 430) return;
    final delta = (speed.abs() > 430 ? speed : drag) > 0 ? -1 : 1;
    final next = navigationShell.currentIndex + delta;
    if (next >= 0 && next < _icons.length) navigationShell.goBranch(next);
  }

  static const List<IconData> _icons = <IconData>[
    Icons.timer_outlined,
    Icons.checklist_rounded,
    Icons.bar_chart_rounded,
    Icons.groups_outlined,
    Icons.link_rounded,
  ];

  static const List<String> _labels = <String>[
    'Timer',
    'Plan',
    'Stats',
    'Group',
    'Pair'
  ];

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: (_) => drag = 0,
        onHorizontalDragUpdate: (details) => drag += details.delta.dx,
        onHorizontalDragEnd: swipe,
        child: Scaffold(
          body: AnimatedBuilder(
              animation: slide,
              child: navigationShell,
              builder: (_, child) {
                final t =
                    reduced ? 1.0 : Curves.easeOutCubic.transform(slide.value);
                return Transform.translate(
                    offset: Offset(direction * 32 * (1 - t), 0),
                    child: Opacity(opacity: .75 + .25 * t, child: child));
              }),
          bottomNavigationBar: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: theme.dividerColor)),
              color: theme.scaffoldBackgroundColor,
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: 62,
                child: Row(
                  children: List<Widget>.generate(_icons.length, (int index) {
                    final bool active = navigationShell.currentIndex == index;
                    return Expanded(
                      child: InkWell(
                        onTap: () => navigationShell.goBranch(index,
                            initialLocation:
                                index == navigationShell.currentIndex),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            AnimatedContainer(
                              duration: reduced
                                  ? Duration.zero
                                  : const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 11, vertical: 4),
                              decoration: BoxDecoration(
                                color: active
                                    ? theme.colorScheme.primary
                                        .withValues(alpha: .13)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Icon(
                                _icons[index],
                                size: 22,
                                color: active
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.secondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _labels[index],
                              style: TextStyle(
                                fontSize: 10,
                                letterSpacing: 0.6,
                                fontWeight:
                                    active ? FontWeight.w700 : FontWeight.w500,
                                color: active
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ));
  }
}
