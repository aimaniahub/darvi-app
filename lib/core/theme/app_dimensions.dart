import 'package:flutter/material.dart';

/// Standard sizing, layout dimensions and responsive breakpoints for Darvi Billing.
class AppDimensions {
  // Standard component heights
  static const double buttonHeight = 48.0;
  static const double buttonHeightCompact = 40.0;
  static const double buttonHeightSm = 32.0;

  static const double inputHeight = 48.0;
  static const double inputHeightCompact = 40.0;

  static const double touchTargetMin = 44.0;

  static const double filterHeight = 38.0;
  static const double searchBarHeight = 48.0;

  static const double headerHeight = 60.0;
  static const double topBarHeight = 56.0;

  static const double listRowHeight = 68.0;
  static const double listRowHeightCompact = 52.0;

  // Icon sizing
  static const double iconSm = 16.0;
  static const double iconMd = 20.0;
  static const double iconLg = 24.0;
  static const double iconXl = 32.0;

  // Radii
  static const double cardRadius = 14.0;
  static const double inputRadius = 10.0;

  // Card padding
  static const EdgeInsets cardPadding = EdgeInsets.all(16.0);
  static const EdgeInsets cardPaddingCompact = EdgeInsets.all(12.0);

  // Responsive Breakpoints
  static const double breakpointCompactPhone = 360.0;
  static const double breakpointStandardPhone = 600.0;
  static const double breakpointTablet = 840.0;
  static const double breakpointDesktop = 1200.0;

  // Legacy aliases
  static const double breakpointMobile = 650.0;

  static bool isCompactPhone(BuildContext context) =>
      MediaQuery.sizeOf(context).width < breakpointCompactPhone;

  static bool isMobile(BuildContext context) =>
      MediaQuery.sizeOf(context).width < breakpointStandardPhone;

  static bool isTablet(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return width >= breakpointStandardPhone && width < breakpointDesktop;
  }

  static bool isDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= breakpointDesktop;
}
