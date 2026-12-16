import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/application/auth_controller.dart';
import '../../features/auth/presentation/devices_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/calls/presentation/alarm_call_screen.dart';
import '../../features/calls/presentation/alarm_settings_screen.dart';
import '../../features/focus/presentation/allowed_apps_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/chat/presentation/chat_screen.dart';
import '../../features/groups/presentation/group_screen.dart';
import '../../features/pair/presentation/pair_screen.dart';
import '../../features/plan/presentation/plan_screen.dart';
import '../../features/stats/presentation/stats_screen.dart';
import '../../features/stealth/presentation/quote_screen.dart';
import '../../features/subjects/presentation/subjects_screen.dart';
import '../../features/timer/presentation/timer_screen.dart';
import '../widgets/app_shell.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

final Provider<GoRouter> routerProvider = Provider<GoRouter>((Ref ref) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/',
    refreshListenable: _AuthListenable(ref),
    redirect: (BuildContext context, GoRouterState state) {
      final AuthState auth = ref.read(authControllerProvider);
      if (auth.status == AuthStatus.loading)
        return state.matchedLocation == '/loading' ? null : '/loading';
      if (state.matchedLocation == '/loading')
        return auth.status == AuthStatus.signedIn ? '/' : '/login';
      final bool signedIn = auth.status == AuthStatus.signedIn;
      final String location = state.matchedLocation;
      final bool onAuth = location == '/login' || location == '/register';
      if (!signedIn && !onAuth) return '/login';
      if (signedIn && onAuth) return '/';
      return null;
    },
    routes: <RouteBase>[
      GoRoute(
          path: '/loading',
          builder: (c, s) =>
              const Scaffold(body: Center(child: CircularProgressIndicator()))),
      GoRoute(
          path: '/login',
          builder: (BuildContext c, GoRouterState s) => const LoginScreen()),
      GoRoute(
          path: '/register',
          builder: (BuildContext c, GoRouterState s) => const RegisterScreen()),
      GoRoute(
          path: '/devices',
          builder: (BuildContext c, GoRouterState s) => const DevicesScreen()),
      GoRoute(
          path: '/subjects',
          builder: (BuildContext c, GoRouterState s) => const SubjectsScreen()),
      GoRoute(
          path: '/focus',
          builder: (BuildContext c, GoRouterState s) => const QuoteScreen()),
      GoRoute(
          path: '/chat',
          builder: (BuildContext c, GoRouterState s) => const ChatScreen()),
      GoRoute(
          path: '/alarm-call',
          builder: (BuildContext c, GoRouterState s) =>
              const AlarmCallScreen()),
      GoRoute(
          path: '/alarm-settings',
          builder: (BuildContext c, GoRouterState s) =>
              const AlarmSettingsScreen()),
      GoRoute(
          path: '/allowed-apps',
          builder: (BuildContext c, GoRouterState s) =>
              const AllowedAppsScreen()),
      StatefulShellRoute.indexedStack(
        builder:
            (BuildContext c, GoRouterState s, StatefulNavigationShell shell) =>
                AppShell(navigationShell: shell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: '/',
                builder: (BuildContext c, GoRouterState s) =>
                    const TimerScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: '/plan',
                builder: (BuildContext c, GoRouterState s) =>
                    const PlanScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: '/stats',
                builder: (BuildContext c, GoRouterState s) =>
                    const StatsScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: '/group',
                builder: (BuildContext c, GoRouterState s) =>
                    const GroupScreen()),
          ]),
          StatefulShellBranch(routes: <RouteBase>[
            GoRoute(
                path: '/pair',
                builder: (BuildContext c, GoRouterState s) =>
                    const PairScreen()),
          ]),
        ],
      ),
    ],
  );
});

/// Lets go_router react to auth changes without rebuilding the shell.
class _AuthListenable extends ChangeNotifier {
  _AuthListenable(Ref ref) {
    _sub = ref.listen<AuthState>(
      authControllerProvider,
      (AuthState? previous, AuthState next) {
        if (previous?.status != next.status) notifyListeners();
      },
    );
  }

  late final ProviderSubscription<AuthState> _sub;

  @override
  void dispose() {
    _sub.close();
    super.dispose();
  }
}
