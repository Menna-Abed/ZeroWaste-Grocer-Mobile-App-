import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/alerts/presentation/alerts_providers.dart';
import '../../features/auth/domain/models/app_user.dart';
import '../../features/auth/presentation/auth_providers.dart';
import '../../features/auth/presentation/widgets/user_avatar.dart';
import '../../features/dashboard/presentation/dashboard_providers.dart';
import '../../features/messaging/presentation/messaging_providers.dart';
import '../../features/notifications/presentation/notifications_providers.dart';
import '../config/app_config.dart';
import '../network/dio_client.dart';
import '../offline/offline_queue_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';

class ScaffoldWithNavBar extends ConsumerStatefulWidget {
  const ScaffoldWithNavBar({
    required this.navigationShell,
    super.key,
  });

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<ScaffoldWithNavBar> createState() => _ScaffoldWithNavBarState();
}

class _ScaffoldWithNavBarState extends ConsumerState<ScaffoldWithNavBar> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (ref.read(appConfigProvider).useMockData) return;
      final user = ref.read(currentUserProvider);
      if (user == null || user.token.isEmpty) return;
      try {
        final dio = ref.read(dioProvider);
        final synced = await OfflineQueueService.syncOfflineQueue(dio, role: user.role);
        if (synced > 0 && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Offline changes synced to server'),
              backgroundColor: AppColors.safe,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (_) {
        // Ignored if network remains unreachable on startup
      }
    });
  }

  @override
  void didUpdateWidget(ScaffoldWithNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.navigationShell.currentIndex != oldWidget.navigationShell.currentIndex) {
      if (widget.navigationShell.currentIndex == 3) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final user = ref.read(currentUserProvider);
          if (user?.role == UserRole.storeManager) {
            markAllReadForStore(ref);
          }
        });
      }
    }
  }

  List<int> _getAvailableBranches(UserRole? role) {
    if (role == UserRole.inventoryAuditor || role == UserRole.inventoryClerk) {
      return [1]; // Catalog only
    } else if (role == UserRole.systemAdmin) {
      return [0, 1, 5, 4]; // Dashboard (0), Catalog (1), Stores (5), Analytics (4)
    } else {
      return [0, 1, 2, 3, 4]; // Store Manager: Dashboard (0), Catalog (1), Reorder (2), Alerts (3), Analytics (4)
    }
  }

  void _onTap(int navIndex) {
    final user = ref.read(currentUserProvider);
    final branches = _getAvailableBranches(user?.role);
    if (navIndex >= 0 && navIndex < branches.length) {
      final branchIndex = branches[navIndex];
      if (branchIndex == 0) {
        ref.invalidate(dashboardMetricsProvider);
      } else if (branchIndex == 3) {
        ref.invalidate(alertsProvider);
        if (user?.role == UserRole.storeManager) {
          markAllReadForStore(ref);
        }
      }
      widget.navigationShell.goBranch(
        branchIndex,
        initialLocation: branchIndex == widget.navigationShell.currentIndex,
      );
    }
  }

  Widget _buildStaticBranchTitle(String label) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final content = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.storefront_rounded,
              color: Colors.white,
              size: 18,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );
        if (!constraints.hasBoundedWidth) return content;
        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: constraints.maxWidth),
          child: content,
        );
      },
    );
  }

  Widget _buildBranchHeader(BuildContext context, List<Store> stores, int activeStoreId) {
    if (stores.isEmpty) {
      return _buildStaticBranchTitle('No Branch Assigned');
    }

    final isValidActive = stores.any((s) => s.id == activeStoreId);
    final validId = isValidActive ? activeStoreId : stores.first.id;
    if (!isValidActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(activeStoreIdProvider) != validId) {
          ref.read(activeStoreIdProvider.notifier).state = validId;
        }
      });
    }

    // Single assigned branch: hide dropdown toggle entirely and render static header text
    if (stores.length == 1) {
      return _buildStaticBranchTitle(stores.first.name);
    }

    // Multiple authorized branches: restrict dropdown strictly to authorized stores
    return DropdownButtonHideUnderline(
      child: DropdownButton<int>(
        value: validId,
        dropdownColor: context.isDarkMode ? AppColors.darkSurface : AppColors.forestGreen,
        icon: const Icon(Icons.arrow_drop_down, color: Colors.white),
        isExpanded: true,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        items: stores.map((store) {
          return DropdownMenuItem<int>(
            value: store.id,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.storefront_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    store.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
        onChanged: (newStoreId) {
          if (newStoreId != null && stores.any((s) => s.id == newStoreId)) {
            ref.read(activeStoreIdProvider.notifier).state = newStoreId;
          }
        },
      ),
    );
  }

  String _roleShortLabel(UserRole role) {
    switch (role) {
      case UserRole.inventoryClerk:
        return 'Clerk';
      case UserRole.inventoryAuditor:
        return 'Auditor';
      case UserRole.systemAdmin:
        return 'Admin';
      case UserRole.storeManager:
        return 'Manager';
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    final storesAsync = ref.watch(authorizedStoresProvider);
    final activeStoreId = ref.watch(activeStoreIdProvider);
    final isManager = user?.role == UserRole.storeManager;
    final notifications = isManager ? ref.watch(notificationsStateProvider) : null;
    final unreadCount = notifications?.unreadCount ?? 0;
    final unreadMessages = ref.watch(totalUnreadMessagesProvider);

    return Scaffold(
      backgroundColor: context.isDarkMode ? AppColors.darkBackground : AppColors.background,
      appBar: AppBar(
        backgroundColor: context.isDarkMode ? AppColors.darkSurface : AppColors.forestGreen,
        elevation: 0,
        titleSpacing: 12,
        title: storesAsync.when(
          data: (stores) => _buildBranchHeader(context, stores, activeStoreId),
          loading: () => const Row(
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Loading stores...',
                  style: TextStyle(color: Colors.white, fontSize: 14),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          error: (error, stack) => const Text(
            'ZeroWaste Grocer',
            style: TextStyle(color: Colors.white, fontSize: 16),
          ),
        ),
        actions: [
          if (user != null)
            Center(
              child: Tooltip(
                message: 'My Profile (${user.name})',
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => context.push('/profile'),
                  child: Container(
                    margin: const EdgeInsets.only(right: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UserAvatar(
                          name: user.name,
                          avatarUrl: user.avatarUrl,
                          radius: 9,
                          backgroundColor: Colors.white.withValues(alpha: 0.25),
                          foregroundColor: Colors.white,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _roleShortLabel(user.role),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (user != null)
            IconButton(
              icon: Badge(
                isLabelVisible: unreadMessages > 0,
                label: Text(unreadMessages > 99 ? '99+' : '$unreadMessages'),
                child: const Icon(Icons.forum_outlined, color: Colors.white, size: 20),
              ),
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.all(6),
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              tooltip: 'Messages',
              onPressed: () => context.push('/messages'),
            ),
          const ThemeToggleButton(),
          const SizedBox(width: 4),
        ],
      ),
      body: widget.navigationShell,
      bottomNavigationBar: (user?.role == UserRole.inventoryAuditor || user?.role == UserRole.inventoryClerk)
          ? BottomAppBar(
              height: 64,
              padding: EdgeInsets.zero,
              color: Theme.of(context).colorScheme.surface,
              surfaceTintColor: Colors.transparent,
              elevation: 2,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Icon(Icons.inventory_2, color: AppColors.forestGreen),
                    SizedBox(height: 4),
                    Text(
                      'Catalog',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.forestGreen,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : NavigationBar(
              selectedIndex: user?.role == UserRole.systemAdmin
                  ? (_getAvailableBranches(user?.role).contains(widget.navigationShell.currentIndex)
                      ? _getAvailableBranches(user?.role).indexOf(widget.navigationShell.currentIndex)
                      : 0)
                  : (_getAvailableBranches(user?.role).contains(widget.navigationShell.currentIndex)
                      ? _getAvailableBranches(user?.role).indexOf(widget.navigationShell.currentIndex)
                      : 0),
              onDestinationSelected: _onTap,
              destinations: user?.role == UserRole.systemAdmin
                  ? const [
                      NavigationDestination(
                        icon: Icon(Icons.dashboard_outlined),
                        selectedIcon: Icon(Icons.dashboard),
                        label: 'Dashboard',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.inventory_2_outlined),
                        selectedIcon: Icon(Icons.inventory_2),
                        label: 'Catalog',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.storefront_outlined),
                        selectedIcon: Icon(Icons.storefront),
                        label: 'Stores',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.insights_outlined),
                        selectedIcon: Icon(Icons.insights),
                        label: 'Analytics',
                      ),
                    ]
                  : [
                      const NavigationDestination(
                        icon: Icon(Icons.dashboard_outlined),
                        selectedIcon: Icon(Icons.dashboard),
                        label: 'Dashboard',
                      ),
                      const NavigationDestination(
                        icon: Icon(Icons.inventory_2_outlined),
                        selectedIcon: Icon(Icons.inventory_2),
                        label: 'Catalog',
                      ),
                      const NavigationDestination(
                        icon: Icon(Icons.autorenew_outlined),
                        selectedIcon: Icon(Icons.autorenew),
                        label: 'Reorder',
                      ),
                      NavigationDestination(
                        icon: Badge(
                          isLabelVisible: isManager && unreadCount > 0,
                          label: Text(unreadCount > 9 ? '9+' : '$unreadCount'),
                          child: const Icon(Icons.notifications_active_outlined),
                        ),
                        selectedIcon: Badge(
                          isLabelVisible: isManager && unreadCount > 0,
                          label: Text(unreadCount > 9 ? '9+' : '$unreadCount'),
                          child: const Icon(Icons.notifications_active),
                        ),
                        label: 'Alerts',
                      ),
                      const NavigationDestination(
                        icon: Icon(Icons.insights_outlined),
                        selectedIcon: Icon(Icons.insights),
                        label: 'Analytics',
                      ),
                    ],
            ),
    );
  }
}
