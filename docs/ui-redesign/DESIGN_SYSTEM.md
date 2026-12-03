# Darvi Billing — Design System Architecture & Specifications

**System Name:** Darvi POS Modern Enterprise Design System  
**Foundation:** Flutter Material 3 + Tabler Icons Plus  
**Brand Identity:** Agricultural Technology & Rural Commerce ERP  
**Target Ergonomics:** High-speed mobile cashiering, 58mm thermal ESC/POS printing, and responsive desktop operations.

---

## 1. Color Palette Tokens

All colors are established in `lib/core/theme/app_colors.dart` and integrated into `AppTheme.light()` and `AppTheme.dark()`.

| Token Name | Hex Code | Semantic Role |
| :--- | :--- | :--- |
| `primary` | `#245B46` | Brand Forest Green for primary actions, selected indicators, and headers |
| `primaryDark` | `#174333` | Deep forest tone for prominent titles and dark brand headers |
| `primaryLight` | `#2E7257` | Lighter forest green for subtle highlights |
| `primaryContainer` | `#E8F2EC` | Soft mint green surface for selected states and active chips |
| `leafAccent` | `#7CB342` | Fresh agricultural leaf green for agricultural badges and accents |
| `background` | `#F5F7F6` | Ultra-clean calm background surface for mobile screens |
| `surface` | `#FFFFFF` | Card, dialog, and panel white background |
| `border` | `#E2E8E4` | Crisp, low-contrast neutral border for enterprise card definition |
| `borderSubtle` | `#EEF2F0` | Subtle dividers and inner cell borders |
| `textPrimary` | `#202B25` | High-contrast dark charcoal for primary readability |
| `textSecondary` | `#68756E` | Supporting label text and secondary information |
| `textMuted` | `#8C9992` | Metadata, timestamps, and inactive icons |
| `success` | `#24865B` | Paid invoices, available stock, positive ledger credits |
| `warning` | `#C78325` | Low stock warnings, pending dues, due dates |
| `error` | `#C44747` | Critical out-of-stock, void sales, delete confirmations |
| `info` | `#3977A8` | Quotations, system notifications, informational status |

---

## 2. Typography System

Defined in `lib/core/theme/app_typography.dart`. Designed for Indian currency readability and long product names.

* **Display / Hero:** `28px`, Bold (`w800`), Letter spacing `-0.5`
* **Page Title:** `21px`, SemiBold/Bold (`w700`), Letter spacing `-0.3`
* **Section Title:** `17px`, SemiBold (`w700`), Letter spacing `-0.2`
* **Card Title:** `15px`, SemiBold (`w600`)
* **Body Regular:** `14px`, Regular (`w400`)
* **Supporting Text:** `12.5px`, Regular (`w400`)
* **Metadata & Badges:** `11.5px`, Medium (`w500`)
* **Financial Total / Amount:** `24px`, Bold (`w800`) with **Tabular Figures (`FontFeature.tabularFigures()`)**

---

## 3. Spacing, Dimensions & Breakpoints

Defined in `lib/core/theme/app_spacing.dart` and `lib/core/theme/app_dimensions.dart`.

* **Spacing Scale:**
  - `xs`: 4px
  - `sm`: 8px
  - `md`: 12px
  - `lg`: 16px
  - `xl`: 24px
  - `xxl`: 32px

* **Component Dimensions:**
  - Standard Button Height: `48px`
  - Compact Button Height: `40px`
  - Input Field Height: `48px`
  - Minimum Touch Target: `44 x 44px`
  - Card Corner Radius: `14px` (`AppRadii.md`)
  - Button Corner Radius: `10-12px` (`AppRadii.md`)

* **Responsive Breakpoints:**
  - Compact Phone: `< 360dp` (single column cards, compact steppers)
  - Standard Phone: `360dp - 599dp` (2x2 KPI grid, responsive lists)
  - Tablet: `600dp - 839dp` (dual-panel POS billing layout, 3-column grids)
  - Large Desktop: `>= 1200dp` (extended split views and high-density data tables)

---

## 4. Shared Component Library

All standardized in `lib/core/widgets/darvi_widgets.dart` and exported via `lib/core/widgets/widgets.dart`:

### A. Layout
1. `DarviPage`: Screen scaffold managing background, safe area, and bottom dock.
2. `DarviPageHeader`: Branded app header with title, subtitle, breadcrumbs, back button, and actions.
3. `DarviSectionHeader`: Category and section dividers.
4. `DarviResponsiveGrid`: Adaptive 2-to-4 column grid.
5. `DarviContentCard`: Standard enterprise card with 1px border.
6. `DarviStickyActionBar`: Bottom checkout dock respecting Android gesture insets.
7. `DarviAdaptiveScaffold`: Root mobile/tablet scaffold.

### B. Data Display
8. `DarviStatCard`: Metric card with trend percentage and icon.
9. `DarviMetricGrid`: 2x2 grid for home and module dashboards.
10. `DarviStatusBadge`: Semantic badge chip (Success, Warning, Error, Info, Neutral).
11. `DarviInfoRow`: Standard label-to-value key-value row.
12. `DarviAmountText`: Tabular rupee amount renderer.
13. `DarviDataListTile`: Card list item for mobile directory lists.
14. `DarviEmptyState`: Clear empty state with call-to-action button.
15. `DarviErrorState`: Resilient error card with retry button.
16. `DarviLoadingState`: Centered loading state.
17. `DarviSkeleton`: Shimmer placeholder for async data.

### C. Inputs
18. `DarviTextField`: Consistent height text field with focus states.
19. `DarviSearchField`: Live search input with leading search icon and trailing clear.
20. `DarviAmountField`: Rupee currency input field.
21. `DarviDropdown`: Dropdown selector with outline border.
22. `DarviDateField`: Date picker field with calendar launcher.
23. `DarviFilterChips`: Horizontal scrolling chip group.
24. `DarviFormSection`: Section grouping card.

### D. Actions
25. `DarviPrimaryButton`: 48px forest green primary action button.
26. `DarviSecondaryButton`: Outlined button for secondary workflows.
27. `DarviIconButton`: 44x44px accessible touch target icon button.
28. `DarviDestructiveButton`: Red outlined danger button for void/delete actions.
29. `DarviActionMenu`: Row-level popup menu.
30. `DarviConfirmationDialog`: Standard safe-action confirmation modal.
31. `DarviBottomSheet`: Mobile bottom sheet with pull handle.

### E. POS Specific
32. `DarviProductCard`: Fast-tap product card with stock badge and price.
33. `DarviQuantityStepper`: Plus/minus increment control.
34. `DarviPaymentMethodTile`: Selectable payment option tile with checkmark.
35. `DarviTaxBreakdown`: Itemized CGST, SGST, IGST tax breakdown.
36. `DarviCheckoutTotalCard`: Grand total summary with round-off and discount.
37. `DarviPrinterStatusCard`: SSEZNIK2POS Bluetooth printer status card.
