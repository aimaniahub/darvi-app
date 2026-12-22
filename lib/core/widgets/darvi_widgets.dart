import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../theme/app_colors.dart';
import '../theme/app_dimensions.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../theme/darvi_icons.dart';
import '../utils/formatters.dart';

// ============================================================================
// 1. LAYOUT COMPONENTS
// ============================================================================

/// Clean page container that automatically manages safe area, background color,
/// responsive max-width on large screens, and optional sticky bottom bar.
class DarviPage extends StatelessWidget {
  const DarviPage({
    super.key,
    required this.body,
    this.header,
    this.stickyBottomBar,
    this.backgroundColor,
    this.floatingActionButton,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.isScrollable = true,
  });

  final PreferredSizeWidget? header;
  final Widget body;
  final Widget? stickyBottomBar;
  final Color? backgroundColor;
  final Widget? floatingActionButton;
  final EdgeInsetsGeometry padding;
  final bool isScrollable;

  @override
  Widget build(BuildContext context) {
    Widget content = body;
    if (isScrollable) {
      content = SingleChildScrollView(
        padding: padding,
        child: body,
      );
    } else {
      content = Padding(
        padding: padding,
        child: body,
      );
    }

    return Scaffold(
      backgroundColor: backgroundColor ?? AppColors.background,
      appBar: header,
      floatingActionButton: floatingActionButton,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: content),
            if (stickyBottomBar != null) stickyBottomBar!,
          ],
        ),
      ),
    );
  }
}

/// Standardized Page Header with Darvi brand accents, subtitle context,
/// optional back button, and actions list.
class DarviPageHeader extends StatelessWidget implements PreferredSizeWidget {
  const DarviPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.breadcrumbs,
    this.actions,
    this.showBackButton = false,
    this.onBackPressed,
    this.bottom,
    this.backgroundColor = Colors.white,
  });

  final String title;
  final String? subtitle;
  final List<String>? breadcrumbs;
  final List<Widget>? actions;
  final bool showBackButton;
  final VoidCallback? onBackPressed;
  final PreferredSizeWidget? bottom;
  final Color backgroundColor;

  @override
  Size get preferredSize => Size.fromHeight(
        (subtitle != null ? 64.0 : 56.0) + (bottom?.preferredSize.height ?? 0.0),
      );

  @override
  Widget build(BuildContext context) {
    final isDarkBg = backgroundColor.computeLuminance() < 0.3;
    final fgColor = isDarkBg ? Colors.white : AppColors.textPrimary;
    final subColor = isDarkBg ? Colors.white70 : AppColors.textSecondary;

    return AppBar(
      backgroundColor: backgroundColor,
      foregroundColor: fgColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      leading: showBackButton
          ? IconButton(
              icon: Icon(DarviIcons.back, size: 22, color: fgColor),
              tooltip: 'Back',
              onPressed: onBackPressed ?? () => Navigator.maybePop(context),
            )
          : null,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (breadcrumbs != null && breadcrumbs!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                breadcrumbs!.join(' / ').toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: isDarkBg ? Colors.white70 : AppColors.primary,
                ),
              ),
            ),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: fgColor,
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: subColor,
              ),
            ),
        ],
      ),
      actions: actions,
      bottom: bottom != null
          ? PreferredSize(
              preferredSize: bottom!.preferredSize,
              child: Container(
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: AppColors.border, width: 1)),
                ),
                child: bottom!,
              ),
            )
          : const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1, thickness: 1, color: AppColors.border),
            ),
    );
  }
}

/// Visual Section Divider Header for groups in drawers, settings, and dashboards.
class DarviSectionHeader extends StatelessWidget {
  const DarviSectionHeader({
    super.key,
    required this.title,
    this.action,
    this.padding = const EdgeInsets.symmetric(vertical: 8),
  });

  final String title;
  final Widget? action;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: AppColors.textSecondary,
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// Responsive Grid layout that cleanly reflows from 2 columns on mobile to
/// 3-4 columns on tablet/desktop, maintaining minimum card readability.
class DarviResponsiveGrid extends StatelessWidget {
  const DarviResponsiveGrid({
    super.key,
    required this.children,
    this.maxColumnsMobile = 2,
    this.crossAxisSpacing = 12.0,
    this.mainAxisSpacing = 12.0,
    this.childAspectRatio = 1.35,
    this.shrinkWrap = true,
    this.physics = const NeverScrollableScrollPhysics(),
  });

  final List<Widget> children;
  final int maxColumnsMobile;
  final double crossAxisSpacing;
  final double mainAxisSpacing;
  final double childAspectRatio;
  final bool shrinkWrap;
  final ScrollPhysics physics;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        int crossAxisCount = maxColumnsMobile;
        if (width < 340) {
          crossAxisCount = 1;
        } else if (width >= 1024) {
          crossAxisCount = 4;
        } else if (width >= 600) {
          crossAxisCount = 3;
        }

        return GridView.count(
          crossAxisCount: crossAxisCount,
          crossAxisSpacing: crossAxisSpacing,
          mainAxisSpacing: mainAxisSpacing,
          childAspectRatio: childAspectRatio,
          shrinkWrap: shrinkWrap,
          physics: physics,
          children: children,
        );
      },
    );
  }
}

/// Content card with crisp border and subtle neutral surface.
class DarviContentCard extends StatelessWidget {
  const DarviContentCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.backgroundColor = AppColors.surface,
    this.borderColor = AppColors.border,
    this.borderRadius = AppRadii.md,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color backgroundColor;
  final Color borderColor;
  final BorderRadius borderRadius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cardWidget = Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: borderRadius,
        border: Border.all(color: borderColor, width: 1),
      ),
      padding: padding,
      child: child,
    );

    if (onTap != null) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: borderRadius,
          onTap: onTap,
          child: cardWidget,
        ),
      );
    }

    return cardWidget;
  }
}

/// Sticky bottom dock for checkout, save forms, and primary actions.
/// Always respects safe area insets and avoids floating over scrollables.
class DarviStickyActionBar extends StatelessWidget {
  const DarviStickyActionBar({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.backgroundColor = Colors.white,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border, width: 1)),
        boxShadow: [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 8,
            offset: Offset(0, -3),
          ),
        ],
      ),
      padding: padding,
      child: SafeArea(top: false, child: child),
    );
  }
}

/// Adaptive Scaffold supporting mobile bottom nav and responsive drawer/rail.
class DarviAdaptiveScaffold extends StatelessWidget {
  const DarviAdaptiveScaffold({
    super.key,
    required this.body,
    this.bottomNavigationBar,
    this.drawer,
    this.endDrawer,
  });

  final Widget body;
  final Widget? bottomNavigationBar;
  final Widget? drawer;
  final Widget? endDrawer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      drawer: drawer,
      endDrawer: endDrawer,
      body: body,
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}

// ============================================================================
// 2. DATA DISPLAY COMPONENTS
// ============================================================================

/// Metric card with tabular numbers, currency symbol, and trend indicator.
class DarviStatCard extends StatelessWidget {
  const DarviStatCard({
    super.key,
    required this.title,
    required this.value,
    this.subtitle,
    this.icon,
    this.trend,
    this.trendColor,
    this.iconColor = AppColors.primary,
    this.iconBackgroundColor,
    this.onTap,
  });

  final String title;
  final String value;
  final String? subtitle;
  final IconData? icon;
  final String? trend;
  final Color? trendColor;
  final Color iconColor;
  final Color? iconBackgroundColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return DarviContentCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              if (icon != null)
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: iconBackgroundColor ?? AppColors.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 16, color: iconColor),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.statValue,
          ),
          if (subtitle != null || trend != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                if (trend != null) ...[
                  Text(
                    trend!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: trendColor ?? AppColors.successText,
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                if (subtitle != null)
                  Expanded(
                    child: Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Responsive Metric Grid container that adapts from 2 columns on mobile
/// to 3 on tablet and 4 on desktop without fixed aspect-ratio overflow.
class DarviMetricGrid extends StatelessWidget {
  const DarviMetricGrid({
    super.key,
    required this.cards,
    this.childAspectRatio = 1.35,
  });

  final List<DarviStatCard> cards;
  final double childAspectRatio;

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final int cols = w < 600
            ? 2
            : w < 960
                ? 3
                : 4;
        final clampedCols = cols.clamp(1, cards.length);
        final rows = <List<DarviStatCard>>[];
        for (var i = 0; i < cards.length; i += clampedCols) {
          rows.add(cards.sublist(i, (i + clampedCols).clamp(0, cards.length)));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var r = 0; r < rows.length; r++) ...[
              if (r > 0) const SizedBox(height: AppSpacing.sm),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < clampedCols; i++) ...[
                      if (i > 0) const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: i < rows[r].length ? rows[r][i] : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Status badge chip for payment status, stock status, and document stages.
class DarviStatusBadge extends StatelessWidget {
  const DarviStatusBadge({
    super.key,
    required this.label,
    this.type = DarviBadgeType.neutral,
    this.icon,
  });

  final String label;
  final DarviBadgeType type;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color fg;

    switch (type) {
      case DarviBadgeType.success:
        bg = AppColors.successContainer;
        fg = AppColors.successText;
        break;
      case DarviBadgeType.warning:
        bg = AppColors.warningContainer;
        fg = AppColors.warningText;
        break;
      case DarviBadgeType.error:
        bg = AppColors.errorContainer;
        fg = AppColors.errorText;
        break;
      case DarviBadgeType.info:
        bg = AppColors.infoContainer;
        fg = AppColors.infoText;
        break;
      case DarviBadgeType.primary:
        bg = AppColors.primaryContainer;
        fg = AppColors.primary;
        break;
      case DarviBadgeType.neutral:
        bg = const Color(0xFFF1F5F3);
        fg = AppColors.textSecondary;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: fg.withValues(alpha: 0.2), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: fg,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

enum DarviBadgeType { success, warning, error, info, primary, neutral }

/// Label/Value row for invoices, orders, and receipt breakdowns.
class DarviInfoRow extends StatelessWidget {
  const DarviInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.isBold = false,
    this.isPrimary = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool isBold;
  final bool isPrimary;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: isPrimary ? 15 : 13,
                fontWeight: isBold ? FontWeight.w700 : FontWeight.w400,
                color: isPrimary ? AppColors.textPrimary : AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: isPrimary ? 16 : 13.5,
              fontWeight: isBold || isPrimary ? FontWeight.w700 : FontWeight.w500,
              color: valueColor ?? (isPrimary ? AppColors.primary : AppColors.textPrimary),
              fontFeatures: AppTypography.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

/// Rupee Amount Text with Tabular Figures formatting.
class DarviAmountText extends StatelessWidget {
  const DarviAmountText({
    super.key,
    required this.amount,
    this.fontSize = 15.0,
    this.fontWeight = FontWeight.w700,
    this.color = AppColors.textPrimary,
  });

  final double amount;
  final double fontSize;
  final FontWeight fontWeight;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      Formatters.currency(amount),
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color,
        fontFeatures: AppTypography.tabularFigures,
      ),
    );
  }
}

/// Standardized List Tile for mobile lists (Products, Customers, Invoices).
class DarviDataListTile extends StatelessWidget {
  const DarviDataListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.badge,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final Widget? badge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadii.md,
        border: Border.all(color: AppColors.border, width: 1),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        onTap: onTap,
        leading: leading,
        title: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              badge!,
            ],
          ],
        ),
        subtitle: subtitle != null
            ? Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              )
            : null,
        trailing: trailing,
      ),
    );
  }
}

/// Illustrated/Iconic Empty State with action button.
class DarviEmptyState extends StatelessWidget {
  const DarviEmptyState({
    super.key,
    required this.title,
    this.subtitle,
    this.icon = DarviIcons.inbox,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.primaryContainer.withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 36, color: AppColors.primary),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AppSpacing.lg),
              DarviPrimaryButton(
                label: actionLabel!,
                onPressed: onAction,
                isFullWidth: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Error State banner / card with retry button.
class DarviErrorState extends StatelessWidget {
  const DarviErrorState({
    super.key,
    required this.message,
    this.onRetry,
  });

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: AppColors.errorContainer,
                shape: BoxShape.circle,
              ),
              child: const Icon(DarviIcons.warning, size: 36, color: AppColors.error),
            ),
            const SizedBox(height: AppSpacing.md),
            const Text(
              'Something went wrong',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: AppSpacing.lg),
              DarviSecondaryButton(
                label: 'Retry',
                icon: DarviIcons.refresh,
                onPressed: onRetry,
                isFullWidth: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Loading indicator state.
class DarviLoadingState extends StatelessWidget {
  const DarviLoadingState({super.key, this.message = 'Loading...'});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            message,
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Shimmer skeleton card for smooth placeholder loading powered by Shimmer.
class DarviSkeleton extends StatelessWidget {
  const DarviSkeleton({
    super.key,
    this.height = 72,
    this.width = double.infinity,
    this.borderRadius = AppRadii.md,
  });

  final double height;
  final double width;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: Colors.grey.shade200,
      highlightColor: Colors.grey.shade50,
      child: Container(
        height: height,
        width: width,
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: borderRadius,
        ),
      ),
    );
  }
}

// ============================================================================
// 3. INPUT COMPONENTS
// ============================================================================

/// Standard form text input with clean borders and consistent height.
class DarviTextField extends StatelessWidget {
  const DarviTextField({
    super.key,
    required this.label,
    this.controller,
    this.hintText,
    this.prefixIcon,
    this.suffixIcon,
    this.keyboardType,
    this.obscureText = false,
    this.readOnly = false,
    this.onChanged,
    this.validator,
    this.maxLines = 1,
    this.autofocus = false,
  });

  final String label;
  final TextEditingController? controller;
  final String? hintText;
  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final TextInputType? keyboardType;
  final bool obscureText;
  final bool readOnly;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;
  final int maxLines;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      readOnly: readOnly,
      onChanged: onChanged,
      validator: validator,
      maxLines: maxLines,
      autofocus: autofocus,
      style: const TextStyle(fontSize: 14, color: AppColors.textPrimary),
      decoration: InputDecoration(
        labelText: label,
        hintText: hintText,
        prefixIcon: prefixIcon != null ? Icon(prefixIcon, size: 20) : null,
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(borderRadius: AppRadii.md, borderSide: const BorderSide(color: AppColors.border)),
        enabledBorder: OutlineInputBorder(borderRadius: AppRadii.md, borderSide: const BorderSide(color: AppColors.border)),
        focusedBorder: OutlineInputBorder(borderRadius: AppRadii.md, borderSide: const BorderSide(color: AppColors.primary, width: 1.8)),
      ),
    );
  }
}

/// Search field with leading magnifying icon and clear action.
class DarviSearchField extends StatelessWidget {
  const DarviSearchField({
    super.key,
    required this.hintText,
    this.controller,
    this.onChanged,
    this.onClear,
  });

  final String hintText;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: AppDimensions.searchBarHeight,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        style: const TextStyle(fontSize: 13.5),
        decoration: InputDecoration(
          hintText: hintText,
          prefixIcon: const Icon(DarviIcons.search, size: 20, color: AppColors.textSecondary),
          suffixIcon: controller != null && controller!.text.isNotEmpty
              ? IconButton(
                  icon: const Icon(DarviIcons.clear, size: 18),
                  onPressed: () {
                    controller!.clear();
                    onClear?.call();
                    onChanged?.call('');
                  },
                )
              : null,
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          border: OutlineInputBorder(borderRadius: AppRadii.md, borderSide: const BorderSide(color: AppColors.border)),
          enabledBorder: OutlineInputBorder(borderRadius: AppRadii.md, borderSide: const BorderSide(color: AppColors.border)),
          focusedBorder: OutlineInputBorder(borderRadius: AppRadii.md, borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
        ),
      ),
    );
  }
}

/// Amount Field specifically for Indian Rupee entry with prefix ₹.
class DarviAmountField extends StatelessWidget {
  const DarviAmountField({
    super.key,
    required this.label,
    this.controller,
    this.onChanged,
    this.readOnly = false,
  });

  final String label;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return DarviTextField(
      label: label,
      controller: controller,
      readOnly: readOnly,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      prefixIcon: DarviIcons.rupee,
      onChanged: onChanged,
    );
  }
}

/// Standardized Dropdown form field.
class DarviDropdown<T> extends StatelessWidget {
  const DarviDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<T>(
      initialValue: value,
      items: items,
      onChanged: onChanged,
      style: const TextStyle(fontSize: 14, color: AppColors.textPrimary),
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(borderRadius: AppRadii.md, borderSide: const BorderSide(color: AppColors.border)),
        enabledBorder: OutlineInputBorder(borderRadius: AppRadii.md, borderSide: const BorderSide(color: AppColors.border)),
      ),
    );
  }
}

/// Date selector field with calendar picker trigger.
class DarviDateField extends StatelessWidget {
  const DarviDateField({
    super.key,
    required this.label,
    required this.selectedDate,
    required this.onDateSelected,
  });

  final String label;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onDateSelected;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: selectedDate,
          firstDate: DateTime(2020),
          lastDate: DateTime(2030),
        );
        if (picked != null) {
          onDateSelected(picked);
        }
      },
      child: IgnorePointer(
        child: DarviTextField(
          label: label,
          controller: TextEditingController(text: Formatters.date(selectedDate)),
          prefixIcon: DarviIcons.calendar,
          readOnly: true,
        ),
      ),
    );
  }
}

/// Filter chips that scroll horizontally on mobile.
class DarviFilterChips extends StatelessWidget {
  const DarviFilterChips({
    super.key,
    required this.options,
    required this.selectedOption,
    required this.onSelected,
  });

  final List<String> options;
  final String selectedOption;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: options.map((opt) {
          final isSelected = opt == selectedOption;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(opt),
              selected: isSelected,
              selectedColor: AppColors.primaryContainer,
              labelStyle: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? AppColors.primary : AppColors.textSecondary,
              ),
              side: BorderSide(
                color: isSelected ? AppColors.primary : AppColors.border,
                width: 1,
              ),
              onSelected: (_) => onSelected(opt),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// Form section grouping with clean title and card wrapper.
class DarviFormSection extends StatelessWidget {
  const DarviFormSection({
    super.key,
    required this.title,
    required this.children,
    this.padding = const EdgeInsets.all(AppSpacing.md),
  });

  final String title;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DarviSectionHeader(title: title),
        DarviContentCard(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// 4. ACTION COMPONENTS
// ============================================================================

/// Forest Green Primary Button with full touch target (48px) and loading state.
class DarviPrimaryButton extends StatelessWidget {
  const DarviPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.isFullWidth = true,
    this.height = AppDimensions.buttonHeight,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool isFullWidth;
  final double height;

  @override
  Widget build(BuildContext context) {
    final btn = FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.5),
        minimumSize: Size(isFullWidth ? double.infinity : 0, height),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.md),
        padding: const EdgeInsets.symmetric(horizontal: 16),
      ),
      onPressed: loading ? null : onPressed,
      child: loading
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, valueColor: AlwaysStoppedAnimation(Colors.white)),
            )
          : Row(
              mainAxisSize: isFullWidth ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18),
                  const SizedBox(width: 8),
                ],
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
              ],
            ),
    );

    return isFullWidth ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

/// Secondary outlined button.
class DarviSecondaryButton extends StatelessWidget {
  const DarviSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isFullWidth = true,
    this.height = AppDimensions.buttonHeight,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool isFullWidth;
  final double height;

  @override
  Widget build(BuildContext context) {
    final btn = OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primary,
        side: const BorderSide(color: AppColors.primary, width: 1.2),
        minimumSize: Size(isFullWidth ? double.infinity : 0, height),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.md),
        padding: const EdgeInsets.symmetric(horizontal: 16),
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: isFullWidth ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18),
            const SizedBox(width: 8),
          ],
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
        ],
      ),
    );

    return isFullWidth ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

/// Icon button with minimum 44x44px touch target.
class DarviIconButton extends StatelessWidget {
  const DarviIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.color = AppColors.textPrimary,
    this.size = 20.0,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: size, color: color),
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints(
        minWidth: AppDimensions.touchTargetMin,
        minHeight: AppDimensions.touchTargetMin,
      ),
    );
  }
}

/// Destructive / Danger button for cancellations, delete, and voids.
class DarviDestructiveButton extends StatelessWidget {
  const DarviDestructiveButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon = DarviIcons.delete,
    this.isFullWidth = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData icon;
  final bool isFullWidth;

  @override
  Widget build(BuildContext context) {
    final btn = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.error,
        side: const BorderSide(color: AppColors.error, width: 1.2),
        minimumSize: Size(isFullWidth ? double.infinity : 0, AppDimensions.buttonHeight),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.md),
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    );

    return isFullWidth ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

/// Action popup menu for table and card rows.
class DarviActionMenu extends StatelessWidget {
  const DarviActionMenu({
    super.key,
    required this.items,
  });

  final List<PopupMenuEntry<dynamic>> items;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<dynamic>(
      icon: const Icon(DarviIcons.moreVertical, size: 20, color: AppColors.textSecondary),
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.md,
        side: const BorderSide(color: AppColors.border),
      ),
      itemBuilder: (context) => items,
    );
  }
}

/// Standardized Confirmation Dialog.
class DarviConfirmationDialog extends StatelessWidget {
  const DarviConfirmationDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.isDestructive = false,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.lg,
        side: const BorderSide(color: AppColors.border),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
      content: Text(message, style: const TextStyle(fontSize: 14, color: AppColors.textSecondary)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: isDestructive ? AppColors.error : AppColors.primary,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}

/// Bottom Sheet Wrapper with rounded top handles and safe insets.
class DarviBottomSheet extends StatelessWidget {
  const DarviBottomSheet({
    super.key,
    required this.title,
    required this.child,
    this.actions,
  });

  final String title;
  final Widget child;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.lg),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  icon: const Icon(DarviIcons.close, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const Divider(height: 16),
            Flexible(child: SingleChildScrollView(child: child)),
            if (actions != null) ...[
              const SizedBox(height: AppSpacing.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: actions!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 5. POS-SPECIFIC COMPONENTS
// ============================================================================

/// Product Card for the Billing Catalog Grid.
class DarviProductCard extends StatelessWidget {
  const DarviProductCard({
    super.key,
    required this.name,
    required this.price,
    required this.stockQty,
    this.categoryName,
    this.unit = 'units',
    this.imageWidget,
    this.imageHeight = 84.0,
    this.onTap,
  });

  final String name;
  final double price;
  final double stockQty;
  final String? categoryName;
  final String unit;
  final Widget? imageWidget;
  final double imageHeight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isOutOfStock = stockQty <= 0;

    return DarviContentCard(
      onTap: isOutOfStock ? null : onTap,
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              height: imageHeight,
              width: double.infinity,
              color: Colors.grey.shade100,
              child: imageWidget ??
                  Center(
                    child: Icon(DarviIcons.products, size: 28, color: Colors.grey.shade400),
                  ),
            ),
          ),
          const SizedBox(height: 6),
          if (categoryName != null)
            Text(
              categoryName!.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: AppColors.textMuted),
            ),
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.2),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                Formatters.currency(price),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                  fontFeatures: AppTypography.tabularFigures,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: isOutOfStock ? AppColors.errorContainer : AppColors.successContainer,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  isOutOfStock ? '0 $unit' : '${stockQty.toStringAsFixed(0)} $unit',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: isOutOfStock ? AppColors.errorText : AppColors.successText,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Quantity stepper for rapid addition/subtraction.
class DarviQuantityStepper extends StatelessWidget {
  const DarviQuantityStepper({
    super.key,
    required this.quantity,
    required this.onIncrement,
    required this.onDecrement,
    this.maxQuantity,
  });

  final double quantity;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final double? maxQuantity;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            icon: const Icon(DarviIcons.remove, size: 16),
            onPressed: onDecrement,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              quantity.toStringAsFixed(quantity == quantity.roundToDouble() ? 0 : 2),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
            icon: const Icon(DarviIcons.add, size: 16),
            onPressed: (maxQuantity != null && quantity >= maxQuantity!) ? null : onIncrement,
          ),
        ],
      ),
    );
  }
}

/// Payment Method Selection Tile with clear selected state.
class DarviPaymentMethodTile extends StatelessWidget {
  const DarviPaymentMethodTile({
    super.key,
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadii.md,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryContainer : Colors.white,
          borderRadius: AppRadii.md,
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.border,
            width: isSelected ? 1.6 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: isSelected ? AppColors.primary : AppColors.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? AppColors.primaryDark : AppColors.textPrimary,
                ),
              ),
            ),
            if (isSelected)
              const Icon(DarviIcons.checkCircle, size: 18, color: AppColors.primary),
          ],
        ),
      ),
    );
  }
}

/// Tax Breakdown summary row block.
class DarviTaxBreakdown extends StatelessWidget {
  const DarviTaxBreakdown({
    super.key,
    required this.taxableAmount,
    required this.cgst,
    required this.sgst,
    this.igst = 0.0,
  });

  final double taxableAmount;
  final double cgst;
  final double sgst;
  final double igst;

  @override
  Widget build(BuildContext context) {
    return DarviContentCard(
      padding: const EdgeInsets.all(AppSpacing.sm),
      backgroundColor: const Color(0xFFFAFCFA),
      child: Column(
        children: [
          DarviInfoRow(label: 'Taxable Amount', value: Formatters.currency(taxableAmount)),
          if (cgst > 0) DarviInfoRow(label: 'CGST', value: Formatters.currency(cgst)),
          if (sgst > 0) DarviInfoRow(label: 'SGST', value: Formatters.currency(sgst)),
          if (igst > 0) DarviInfoRow(label: 'IGST', value: Formatters.currency(igst)),
        ],
      ),
    );
  }
}

/// Checkout Total Summary Card.
class DarviCheckoutTotalCard extends StatelessWidget {
  const DarviCheckoutTotalCard({
    super.key,
    required this.subtotal,
    required this.tax,
    required this.discount,
    required this.roundOff,
    required this.total,
  });

  final double subtotal;
  final double tax;
  final double discount;
  final double roundOff;
  final double total;

  @override
  Widget build(BuildContext context) {
    return DarviContentCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        children: [
          DarviInfoRow(label: 'Subtotal', value: Formatters.currency(subtotal)),
          if (discount > 0)
            DarviInfoRow(
              label: 'Discount',
              value: '-${Formatters.currency(discount)}',
              valueColor: AppColors.successText,
            ),
          DarviInfoRow(label: 'Total Tax (GST)', value: Formatters.currency(tax)),
          if (roundOff != 0)
            DarviInfoRow(label: 'Round-off', value: Formatters.currency(roundOff)),
          const Divider(height: 16),
          DarviInfoRow(
            label: 'Total Amount Due',
            value: Formatters.currency(total),
            isPrimary: true,
            isBold: true,
          ),
        ],
      ),
    );
  }
}

/// Thermal Printer connection status card for checkout and settings.
class DarviPrinterStatusCard extends StatelessWidget {
  const DarviPrinterStatusCard({
    super.key,
    required this.printerName,
    required this.isConnected,
    this.connectionType = 'Bluetooth Classic SPP',
    this.paperFormat = '58mm (32 col)',
    this.onTestPrint,
    this.onConfigure,
  });

  final String printerName;
  final bool isConnected;
  final String connectionType;
  final String paperFormat;
  final VoidCallback? onTestPrint;
  final VoidCallback? onConfigure;

  @override
  Widget build(BuildContext context) {
    return DarviContentCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isConnected ? AppColors.successContainer : Colors.grey.shade100,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              DarviIcons.printer,
              size: 24,
              color: isConnected ? AppColors.success : AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      printerName,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    const SizedBox(width: 8),
                    DarviStatusBadge(
                      label: isConnected ? 'READY' : 'OFFLINE',
                      type: isConnected ? DarviBadgeType.success : DarviBadgeType.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '$connectionType • $paperFormat',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          if (onTestPrint != null)
            TextButton(
              onPressed: onTestPrint,
              child: const Text('Test Print'),
            ),
        ],
      ),
    );
  }
}
