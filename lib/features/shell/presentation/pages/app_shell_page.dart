import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme/app_theme.dart';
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

  static const _adminMobileTabs = [
    '/home',
    '/pos',
    '/products',
    '/crm',
  ];

  static const _employeeMobileTabs = [
    '/home',
    '/pos',
    '/employee-requests',
    '/attendance',
  ];

  int _currentMobileIndex(bool isAdmin) {
    if (currentPath.startsWith('/home')) return 0;
    if (currentPath.startsWith('/pos')) return 1;
    if (isAdmin) {
      if (currentPath.startsWith('/products') ||
          currentPath.startsWith('/inventory') ||
          currentPath.startsWith('/purchases')) {
        return 2;
      }
      if (currentPath.startsWith('/crm') ||
          currentPath.startsWith('/plots') ||
          currentPath.startsWith('/bookings') ||
          currentPath.startsWith('/quotations')) {
        return 3;
      }
    } else {
      if (currentPath.startsWith('/employee-requests')) return 2;
      if (currentPath.startsWith('/attendance')) return 3;
    }
    return 4; // 'Menu' if outside the 4 main tabs
  }

  bool _resolveIsAdmin(BuildContext context) {
    try {
      return context.watch<AppCubit>().isAdmin;
    } catch (_) {
      return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 720;
    final isAdmin = _resolveIsAdmin(context);
    final selectedIdx = _currentMobileIndex(isAdmin);
    final tabs = isAdmin ? _adminMobileTabs : _employeeMobileTabs;

    return Scaffold(
      key: AppShellPage.scaffoldKey,
      endDrawer: _buildAppDrawer(context, isAdmin),
      body: child,
      bottomNavigationBar: isMobile
          ? SafeArea(
              top: false,
              child: NavigationBar(
                selectedIndex: selectedIdx,
                destinations: isAdmin
                    ? const [
                        NavigationDestination(
                          icon: Icon(DarviIcons.dashboard),
                          selectedIcon: Icon(DarviIcons.dashboard),
                          label: 'Home',
                        ),
                        NavigationDestination(
                          icon: Icon(DarviIcons.posBilling),
                          selectedIcon: Icon(DarviIcons.posBilling),
                          label: 'Billing',
                        ),
                        NavigationDestination(
                          icon: Icon(DarviIcons.products),
                          selectedIcon: Icon(DarviIcons.products),
                          label: 'Stock',
                        ),
                        NavigationDestination(
                          icon: Icon(DarviIcons.crm),
                          selectedIcon: Icon(DarviIcons.crm),
                          label: 'CRM',
                        ),
                        NavigationDestination(
                          icon: Icon(DarviIcons.menu),
                          selectedIcon: Icon(DarviIcons.menu),
                          label: 'Menu',
                        ),
                      ]
                    : const [
                        NavigationDestination(
                          icon: Icon(DarviIcons.dashboard),
                          selectedIcon: Icon(DarviIcons.dashboard),
                          label: 'Home',
                        ),
                        NavigationDestination(
                          icon: Icon(DarviIcons.posBilling),
                          selectedIcon: Icon(DarviIcons.posBilling),
                          label: 'Billing',
                        ),
                        NavigationDestination(
                          icon: Icon(DarviIcons.checkCircle),
                          selectedIcon: Icon(DarviIcons.checkCircle),
                          label: 'Requests',
                        ),
                        NavigationDestination(
                          icon: Icon(DarviIcons.calendar),
                          selectedIcon: Icon(DarviIcons.calendar),
                          label: 'Attendance',
                        ),
                        NavigationDestination(
                          icon: Icon(DarviIcons.menu),
                          selectedIcon: Icon(DarviIcons.menu),
                          label: 'Menu',
                        ),
                      ],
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
  }

  Widget _buildAppDrawer(BuildContext context, bool isAdmin) {
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            // Drawer Header with Darvi Branding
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
                          DarviCorporateInfo.businessName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.primaryDark),
                        ),
                        Text(
                          'GSTIN: ${DarviCorporateInfo.gstin}',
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

            // Navigation Items organized into clear module categories
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: isAdmin
                    ? [
                        // Operations
                        const _SectionHeader(title: 'OPERATIONS'),
                        _DrawerItem(icon: DarviIcons.dashboard, label: 'Dashboard', path: '/home', current: currentPath),
                        _DrawerItem(icon: DarviIcons.posBilling, label: 'POS Billing', path: '/pos', current: currentPath),
                        _DrawerItem(icon: DarviIcons.checkCircle, label: 'Employee Requests', path: '/admin-requests', current: currentPath),
                        _DrawerItem(icon: DarviIcons.deliveries, label: 'Deliveries & Logistics', path: '/deliveries', current: currentPath),
                        _DrawerItem(icon: DarviIcons.quotations, label: 'Quotations', path: '/quotations', current: currentPath),

                        const Divider(height: 16),
                        // Catalog & Inventory
                        const _SectionHeader(title: 'CATALOG & INVENTORY'),
                        _DrawerItem(icon: DarviIcons.products, label: 'Products Catalog', path: '/products', current: currentPath),
                        _DrawerItem(icon: DarviIcons.inventory, label: 'Stock & Inventory Central', path: '/inventory', current: currentPath),
                        _DrawerItem(icon: DarviIcons.purchases, label: 'Purchases & Inward Stock', path: '/purchases', current: currentPath),

                        const Divider(height: 16),
                        // Vikshha Farmlands
                        const _SectionHeader(title: 'VIKSHHA FARMLANDS'),
                        _DrawerItem(icon: DarviIcons.crm, label: 'Farmland CRM & Leads', path: '/crm', current: currentPath),
                        _DrawerItem(icon: DarviIcons.plots, label: 'Projects & Plots', path: '/plots', current: currentPath),
                        _DrawerItem(icon: DarviIcons.bookings, label: 'Plot Bookings & Deeds', path: '/bookings', current: currentPath),

                        const Divider(height: 16),
                        // Financials & HR
                        const _SectionHeader(title: 'FINANCIALS & HR'),
                        _DrawerItem(icon: DarviIcons.accounts, label: 'Accounts & Ledger', path: '/financials', current: currentPath),
                        _DrawerItem(icon: DarviIcons.parties, label: 'Customers & Suppliers', path: '/parties', current: currentPath),
                        _DrawerItem(icon: DarviIcons.employees, label: 'Employees, Attendance & Payroll', path: '/employees', current: currentPath),
                        _DrawerItem(icon: DarviIcons.reports, label: 'Reports & Business Analytics', path: '/reports', current: currentPath),

                        const Divider(height: 16),
                        // System
                        const _SectionHeader(title: 'SYSTEM'),
                        _DrawerItem(icon: DarviIcons.settings, label: 'System Settings', path: '/settings', current: currentPath),
                      ]
                    : [
                        // Employee-focused Navigation
                        const _SectionHeader(title: 'EMPLOYEE WORKSPACE'),
                        _DrawerItem(icon: DarviIcons.dashboard, label: 'Dashboard', path: '/home', current: currentPath),
                        _DrawerItem(icon: DarviIcons.posBilling, label: 'POS Billing', path: '/pos', current: currentPath),
                        _DrawerItem(icon: DarviIcons.quotations, label: 'Quotations', path: '/quotations', current: currentPath),
                        _DrawerItem(icon: DarviIcons.checkCircle, label: 'My Requests & Billed Customers', path: '/employee-requests', current: currentPath),
                        _DrawerItem(icon: DarviIcons.calendar, label: 'My Attendance & Leave', path: '/attendance', current: currentPath),
                        _DrawerItem(icon: DarviIcons.accounts, label: 'My Payouts & Incentives', path: '/employee-payouts', current: currentPath),
                        const Divider(height: 16),
                        const _SectionHeader(title: 'CUSTOMERS'),
                        _DrawerItem(icon: DarviIcons.parties, label: 'Customers', path: '/parties', current: currentPath),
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
  });

  final IconData icon;
  final String label;
  final String path;
  final String current;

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
