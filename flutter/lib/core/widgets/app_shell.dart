import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class AppShell extends StatelessWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  static const List<IconData> _icons = <IconData>[
    Icons.timer_outlined,
    Icons.checklist_rounded,
    Icons.bar_chart_rounded,
    Icons.groups_outlined,
    Icons.link_rounded,
  ];

  static const List<String> _labels = <String>['Timer', 'Plan', 'Stats', 'Group', 'Pair'];

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      body: navigationShell,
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
                    onTap: () => navigationShell.goBranch(index, initialLocation: index == navigationShell.currentIndex),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: active ? theme.colorScheme.onSurface : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                          child: Icon(
                            _icons[index],
                            size: 22,
                            color: active ? theme.colorScheme.onSurface : theme.colorScheme.secondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _labels[index],
                          style: TextStyle(
                            fontSize: 10,
                            letterSpacing: 0.6,
                            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                            color: active ? theme.colorScheme.onSurface : theme.colorScheme.secondary,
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
    );
  }
}
