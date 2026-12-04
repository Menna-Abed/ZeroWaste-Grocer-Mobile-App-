import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/presentation/screens/branches_screen.dart';
import '../../features/alerts/presentation/screens/alerts_screen.dart';
import '../../features/analytics/presentation/screens/analytics_screen.dart';
import '../../features/auth/domain/models/app_user.dart';
import '../../features/auth/presentation/auth_providers.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/profile_screen.dart';
import '../../features/catalog/presentation/screens/catalog_screen.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../../features/messaging/presentation/screens/chat_thread_screen.dart';
import '../../features/messaging/presentation/screens/inbox_screen.dart';
import '../../features/reorder/presentation/screens/reorder_screen.dart';
import 'scaffold_with_nav_bar.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

class RouterRefreshNotifier extends ChangeNotifier {
  RouterRefreshNotifier(Ref ref) {
    ref.listen(currentUserProvider, (previous, next) {
      notifyListeners();
    });
  }
}

/// Allowed paths per role to prevent unauthorized deep linking
final Map<UserRole, Set<String>> _allowedPaths = {
  UserRole.inventoryClerk: {'/catalog', '/messages', '/profile'},
  UserRole.inventoryAuditor: {'/catalog', '/messages', '/profile'},
  UserRole.storeManager: {'/dashboard', '/catalog', '/reorder', '/alerts', '/analytics', '/messages', '/profile'},
  UserRole.systemAdmin: {'/dashboard', '/catalog', '/stores', '/analytics', '/messages', '/profile'},
};

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = RouterRefreshNotifier(ref);
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/dashboard',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final user = ref.read(currentUserProvider);
      final isLoggingIn = state.matchedLocation == '/login';
      final isNoBranch = state.matchedLocation == '/no-branch';

      if (user == null && !isLoggingIn) {
        return '/login';
      }
      if (user != null) {
        final hasNoBranch =
            user.role != UserRole.systemAdmin && user.effectiveAssignedStores.isEmpty;
        if (hasNoBranch) {
          return isNoBranch ? null : '/no-branch';
        }
        if (isLoggingIn || isNoBranch) {
          final isClerkOrAuditor =
              user.role == UserRole.inventoryClerk || user.role == UserRole.inventoryAuditor;
          return isClerkOrAuditor ? '/catalog' : '/dashboard';
        }
        final allowed = _allowedPaths[user.role] ?? {'/catalog', '/messages'};
        final loc = state.matchedLocation;
        final isAllowed = allowed.contains(loc) || loc.startsWith('/messages/');
        if (!isAllowed) {
          final isClerkOrAuditor =
              user.role == UserRole.inventoryClerk || user.role == UserRole.inventoryAuditor;
          return isClerkOrAuditor ? '/catalog' : '/dashboard';
        }
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/no-branch',
        name: 'no-branch',
        builder: (context, state) => const _NoBranchAssignedScreen(),
      ),
      GoRoute(
        path: '/profile',
        name: 'profile',
        builder: (context, state) => const ProfileScreen(),
      ),
      GoRoute(
        path: '/messages',
        name: 'messages',
        builder: (context, state) => const InboxScreen(),
        routes: [
          GoRoute(
            path: ':threadId',
            name: 'chat-thread',
            builder: (context, state) {
              final threadId =
                  int.tryParse(state.pathParameters['threadId'] ?? '') ?? 1;
              return ChatThreadScreen(threadId: threadId);
            },
          ),
        ],
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return ScaffoldWithNavBar(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/dashboard',
                name: 'dashboard',
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/catalog',
                name: 'catalog',
                builder: (context, state) => const CatalogScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/reorder',
                name: 'reorder',
                builder: (context, state) => const ReorderScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/alerts',
                name: 'alerts',
                builder: (context, state) => const AlertsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/analytics',
                name: 'analytics',
                builder: (context, state) => const AnalyticsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/stores',
                name: 'stores',
                builder: (context, state) => const BranchesScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

class _NoBranchAssignedScreen extends ConsumerWidget {
  const _NoBranchAssignedScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ZeroWaste Grocer'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout_rounded),
            tooltip: 'Log Out',
            onPressed: () async {
              await ref.read(authRepositoryProvider).logout();
              ref.read(currentUserProvider.notifier).state = null;
              ref.read(activeStoreIdProvider.notifier).state = 1;
              if (context.mounted) {
                context.go('/login');
              }
            },
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.store_mall_directory_outlined, size: 64, color: Colors.orange),
              const SizedBox(height: 16),
              Text(
                'No Branch Assigned',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Your account is not assigned to any active branch. Please contact your System Administrator.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () async {
                  await ref.read(authRepositoryProvider).logout();
                  ref.read(currentUserProvider.notifier).state = null;
                  ref.read(activeStoreIdProvider.notifier).state = 1;
                  if (context.mounted) {
                    context.go('/login');
                  }
                },
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Back to Login'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
