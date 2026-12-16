import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_scope.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/services/live_notification_service.dart';
import '../../../../core/state/app_cubit.dart';
import '../../../../core/theme/darvi_icons.dart';
import '../../../../data/local/seed/seed_data.dart';

class AppShellPage extends StatelessWidget {
  const AppShellPage({
    super.key,
    required this.currentPath,
    required this.child,
  });

  final String currentPath;
  final Widget child;

  static final GlobalKey<ScaffoldState> scaffoldKey = GlobalKey<ScaffoldState>();

  /// Smoothly toggles or opens the right-hand navigation drawer across all screens & platforms
  static void openDrawer(BuildContext context) {
    if (scaffoldKey.currentState != null) {
      if (scaffoldKey.currentState!.isEndDrawerOpen) {
        scaffoldKey.currentState!.closeEndDrawer();
      } else {
        scaffoldKey.currentState!.openEndDrawer();
      }
    } else {
      final scaffold = Scaffold.maybeOf(context);
      if (scaffold != null) {
        if (scaffold.isEndDrawerOpen) {
          scaffold.closeEndDrawer();
        } else {
          scaffold.openEndDrawer();
        }
      } else {
        context.findRootAncestorStateOfType<ScaffoldState>()?.openEndDrawer();
      }
    }
  }

  static void toggleSidebar(BuildContext context) {
    openDrawer(context);
  }

  List<String> _mobileTabsForRole(UserRole role) {
    if (role == UserRole.admin || role == UserRole.manager) {
      return const ['/home', '/pos', '/products', '/billed-invoices'];
    }
    if (role == UserRole.fieldOfficer) {
      return const ['/home', '/crm', '/deliveries', '/attendance'];
    }
    if (role == UserRole.agronomist) {
      return const ['/home', '/products', '/plots', '/attendance'];
    }
    return const ['/home', '/pos', '/employee-payouts', '/attendance'];
  }

  int _currentMobileIndex(UserRole role, List<String> tabs) {
    for (var i = 0; i < tabs.length; i++) {
      final t = tabs[i];
      if (currentPath == t || currentPath.startsWith('$t/')) return i;
    }
    if ((role == UserRole.admin || role == UserRole.manager) &&
        (currentPath.startsWith('/inventory') || currentPath.startsWith('/purchases'))) {
      return 2;
    }
    return 4; // 'Menu'
  }

  UserRole _resolveRole(BuildContext context) {
    try {
      return context.watch<AppCubit>().currentRole;
    } catch (_) {
      return UserRole.admin;
    }
  }

  Widget _badgedIcon(IconData icon, int count) {
    if (count <= 0) return Icon(icon);
    return Badge(
      isLabelVisible: count > 0,
      label: Text(count > 99 ? '99+' : '$count', style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold)),
      backgroundColor: AppColors.error,
      child: Icon(icon),
    );
  }

  Future<LiveNotificationSummary> _loadBadges(BuildContext context, UserRole role) async {
    try {
      final deps = AppScope.of(context);
      final session = context.read<AppCubit>().state.session;
      return await LiveNotificationService(deps.database).load(
        role: role,
        employeeId: session?.userId,
        employeeName: session?.displayName,
      );
    } catch (_) {
      return const LiveNotificationSummary();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 720;
    final role = _resolveRole(context);
    final tabs = _mobileTabsForRole(role);
    final selectedIdx = _currentMobileIndex(role, tabs);

    return FutureBuilder<LiveNotificationSummary>(
      future: _loadBadges(context, role),
      builder: (context, badgeSnap) {
        final badges = badgeSnap.data ?? const LiveNotificationSummary();

        List<NavigationDestination> destinationsForRole() {
          if (role == UserRole.admin || role == UserRole.manager) {
            return [
              NavigationDestination(
                icon: _badgedIcon(DarviIcons.dashboard, badges.totalCount),
                selectedIcon: _badgedIcon(DarviIcons.dashboard, badges.totalCount),
                label: 'Home',
              ),
              const NavigationDestination(icon: Icon(DarviIcons.posBilling), selectedIcon: Icon(DarviIcons.posBilling), label: 'Billing'),
              NavigationDestination(
                icon: _badgedIcon(DarviIcons.products, badges.lowStockCount),
                selectedIcon: _badgedIcon(DarviIcons.products, badges.lowStockCount),
                label: 'Stock',
              ),
              const NavigationDestination(icon: Icon(DarviIcons.checkCircle), selectedIcon: Icon(DarviIcons.reports), label: 'Billed'),
              NavigationDestination(
                icon: _badgedIcon(DarviIcons.menu, badges.pendingRequestsCount + badges.pendingLeavesCount),
                selectedIcon: _badgedIcon(DarviIcons.menu, badges.pendingRequestsCount + badges.pendingLeavesCount),
                label: 'Menu',
              ),
            ];
          }
          if (role == UserRole.fieldOfficer) {
            return [
              NavigationDestination(icon: _badgedIcon(DarviIcons.dashboard, badges.totalCount), selectedIcon: _badgedIcon(DarviIcons.dashboard, badges.totalCount), label: 'Home'),
              const NavigationDestination(icon: Icon(DarviIcons.crm), selectedIcon: Icon(DarviIcons.crm), label: 'CRM'),
              const NavigationDestination(icon: Icon(DarviIcons.deliveries), selectedIcon: Icon(DarviIcons.deliveries), label: 'Deliveries'),
              NavigationDestination(icon: _badgedIcon(DarviIcons.calendar, badges.pendingLeavesCount), selectedIcon: _badgedIcon(DarviIcons.calendar, badges.pendingLeavesCount), label: 'Attendance'),
              const NavigationDestination(icon: Icon(DarviIcons.menu), selectedIcon: Icon(DarviIcons.menu), label: 'Menu'),
            ];
          }
          if (role == UserRole.agronomist) {
            return [
              NavigationDestination(icon: _badgedIcon(DarviIcons.dashboard, badges.totalCount), selectedIcon: _badgedIcon(DarviIcons.dashboard, badges.totalCount), label: 'Home'),
              const NavigationDestination(icon: Icon(DarviIcons.leaf), selectedIcon: Icon(DarviIcons.leaf), label: 'Plants'),
              const NavigationDestination(icon: Icon(DarviIcons.plots), selectedIcon: Icon(DarviIcons.plots), label: 'Plots'),
              NavigationDestination(icon: _badgedIcon(DarviIcons.calendar, badges.pendingLeavesCount), selectedIcon: _badgedIcon(DarviIcons.calendar, badges.pendingLeavesCount), label: 'Attendance'),
              const NavigationDestination(icon: Icon(DarviIcons.menu), selectedIcon: Icon(DarviIcons.menu), label: 'Menu'),
            ];
          }
          return [
            NavigationDestination(icon: _badgedIcon(DarviIcons.dashboard, badges.totalCount), selectedIcon: _badgedIcon(DarviIcons.dashboard, badges.totalCount), label: 'Home'),
            const NavigationDestination(icon: Icon(DarviIcons.posBilling), selectedIcon: Icon(DarviIcons.posBilling), label: 'Billing'),
            NavigationDestination(icon: _badgedIcon(DarviIcons.accounts, badges.payoutUpdatesCount), selectedIcon: _badgedIcon(DarviIcons.accounts, badges.payoutUpdatesCount), label: 'Payouts'),
            NavigationDestination(icon: _badgedIcon(DarviIcons.calendar, badges.pendingLeavesCount), selectedIcon: _badgedIcon(DarviIcons.calendar, badges.pendingLeavesCount), label: 'Attendance'),
            const NavigationDestination(icon: Icon(DarviIcons.menu), selectedIcon: Icon(DarviIcons.menu), label: 'Menu'),
          ];
        }

        return Scaffold(
          key: AppShellPage.scaffoldKey,
          endDrawer: _buildAppDrawer(context, role, badges),
          body: ColoredBox(
            color: AppColors.surface,
            child: SafeArea(
              top: true,
              bottom: false,
              child: child,
            ),
          ),
          bottomNavigationBar: isMobile
              ? SafeArea(
                  top: false,
                  child: NavigationBar(
                    selectedIndex: selectedIdx,
                    destinations: destinationsForRole(),
                    onDestinationSelected: (index) {
                      if (index == 4) {
                        openDrawer(context);
                        return;
                      }
                      if (index == selectedIdx) return;
                      context.go(tabs[index]);
                    },
                  ),
                )
              : null,
        );
      },
    );
  }

  Widget _buildAppDrawer(BuildContext context, UserRole role, LiveNotificationSummary badges) {
    final session = context.watch<AppCubit>().state.session;
    bool can(PermissionModule m) => PermissionMatrix.can(role, m, PermissionAction.view);

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            // Drawer Header with Darvi Branding & Active Role
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              decoration: BoxDecoration(
                color: AppColors.primaryContainer.withValues(alpha: 0.5),
                border: const Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.asset(
                      'assets/darvi_icon.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const Icon(DarviIcons.leaf, color: AppColors.primary, size: 26),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          session?.displayName ?? DarviCorporateInfo.businessName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.primaryDark),
                        ),
                        Text(
                          'Role: ${role.displayName} • ${DarviCorporateInfo.businessName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(DarviIcons.close, size: 20),
                    tooltip: 'Close Menu',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Navigation Items dynamically filtered by PermissionMatrix
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  const _SectionHeader(title: 'OPERATIONS'),
                  if (can(PermissionModule.dashboard))
                    _DrawerItem(icon: DarviIcons.dashboard, label: 'Dashboard', path: '/home', current: currentPath),
                  if (can(PermissionModule.pos))
                    _DrawerItem(icon: DarviIcons.posBilling, label: 'POS Billing', path: '/pos', current: currentPath),
                  if (!can(PermissionModule.employees) && can(PermissionModule.pos))
                    _DrawerItem(icon: DarviIcons.billing, label: 'Sales & Receipt History', path: '/billed-invoices', current: currentPath, badgeCount: badges.pendingRequestsCount),
                  if (!can(PermissionModule.employees) && can(PermissionModule.attendance))
                    _DrawerItem(icon: DarviIcons.calendar, label: 'My Attendance & Leave', path: '/attendance', current: currentPath, badgeCount: badges.pendingLeavesCount),
                  if (!can(PermissionModule.employees) && can(PermissionModule.payroll))
                    _DrawerItem(icon: DarviIcons.accounts, label: 'My Payouts & Incentives', path: '/employee-payouts', current: currentPath, badgeCount: badges.payoutUpdatesCount),
                  if (can(PermissionModule.quotations))
                    _DrawerItem(icon: DarviIcons.quotations, label: 'Quotations', path: '/quotations', current: currentPath),
                  if (can(PermissionModule.deliveries))
                    _DrawerItem(icon: DarviIcons.deliveries, label: 'Deliveries & Logistics', path: '/deliveries', current: currentPath),
                  if (PermissionMatrix.can(role, PermissionModule.reports, PermissionAction.export))
                    _DrawerItem(icon: DarviIcons.reports, label: 'Billed Invoices & Analytics', path: '/billed-invoices', current: currentPath),
                  if (can(PermissionModule.plots)) ...[
                    _DrawerItem(icon: DarviIcons.plots, label: 'Plots & Plantations', path: '/plots', current: currentPath),
                    _DrawerItem(icon: DarviIcons.bookings, label: 'Plot Bookings', path: '/bookings', current: currentPath),
                  ],
                  if (can(PermissionModule.crm))
                    _DrawerItem(icon: DarviIcons.crm, label: 'CRM & Site Visits', path: '/crm', current: currentPath),

                  if (can(PermissionModule.products) || can(PermissionModule.inventory) || can(PermissionModule.purchases)) ...[
                    const Divider(height: 16),
                    const _SectionHeader(title: 'PLANT CATALOG & INVENTORY'),
                    if (can(PermissionModule.products))
                      _DrawerItem(icon: DarviIcons.leaf, label: 'Plant & Nursery Catalog', path: '/products', current: currentPath, badgeCount: badges.lowStockCount),
                    if (can(PermissionModule.inventory))
                      _DrawerItem(icon: DarviIcons.inventory, label: 'Stock & Inventory Central', path: '/inventory', current: currentPath),
                    if (can(PermissionModule.purchases))
                      _DrawerItem(icon: DarviIcons.purchases, label: 'Purchases & Inward Stock', path: '/purchases', current: currentPath),
                  ],

                  const Divider(height: 16),
                  const _SectionHeader(title: 'PARTIES, HR & FINANCIALS'),
                  if (can(PermissionModule.financials))
                    _DrawerItem(icon: DarviIcons.accounts, label: 'Accounts & Ledger', path: '/financials', current: currentPath),
                  if (can(PermissionModule.parties))
                    _DrawerItem(icon: DarviIcons.parties, label: 'Customers & Suppliers', path: '/parties', current: currentPath),
                  if (can(PermissionModule.employees))
                    _DrawerItem(icon: DarviIcons.employees, label: 'Employees, Attendance & Payroll', path: '/employees', current: currentPath, badgeCount: badges.pendingRequestsCount + badges.pendingLeavesCount),
                  if (PermissionMatrix.can(role, PermissionModule.reports, PermissionAction.export))
                    _DrawerItem(icon: DarviIcons.reports, label: 'Reports & Business Analytics', path: '/reports', current: currentPath),

                  if (can(PermissionModule.settings)) ...[
                    const Divider(height: 16),
                    const _SectionHeader(title: 'SYSTEM'),
                    _DrawerItem(
                      icon: DarviIcons.settings,
                      label: role == UserRole.admin ? 'System Settings' : 'Settings (Reset PIN)',
                      path: '/settings',
                      current: currentPath,
                    ),
                  ],
                ],
              ),
            ),

            // Logout Footer
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: const BorderSide(color: AppColors.error),
                  ),
                  icon: const Icon(DarviIcons.logout, size: 18),
                  label: const Text('Logout Session'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.read<AppCubit>().logout();
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: Colors.grey.shade600,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _DrawerItem extends StatelessWidget {
  const _DrawerItem({
    required this.icon,
    required this.label,
    required this.path,
    required this.current,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final String path;
  final String current;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final selected = current == path || current.startsWith('$path/');
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: selected ? AppColors.primaryContainer.withValues(alpha: 0.7) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          leading: Icon(icon, color: selected ? AppColors.primary : Colors.grey.shade700, size: 20),
          title: Text(
            label,
            style: TextStyle(
              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              fontSize: 13.5,
              color: selected ? AppColors.primaryDark : AppColors.textPrimary,
            ),
          ),
          trailing: badgeCount > 0
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.error,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badgeCount > 99 ? '99+' : '$badgeCount',
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                  ),
                )
              : null,
          selected: selected,
          onTap: () {
            Navigator.of(context).pop();
            if (!selected) context.go(path);
          },
        ),
      ),
    );
  }
}
