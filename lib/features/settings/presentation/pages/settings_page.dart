import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import '../../../../app/app_scope.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/services/thermal_printer_service.dart';
import '../../../../core/state/app_cubit.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../domain/entities/app_entities.dart';
import '../../../pos/presentation/widgets/pos_thermal_receipt_preview.dart';
import '../cubit/settings_cubit.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, this.cubit});

  final SettingsCubit? cubit;

  @override
  Widget build(BuildContext context) {
    final deps = AppScope.of(context);
    return BlocProvider(
      create: (_) => cubit ?? (SettingsCubit(
        settingsRepository: deps.settingsRepository,
        authRepository: deps.authRepository,
        receiptPdfService: deps.receiptPdfService,
        employeeRepository: deps.employeeRepository,
      )..load()),
      child: const _SettingsView(),
    );
  }
}

class _SettingsView extends StatelessWidget {
  const _SettingsView();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return BlocConsumer<SettingsCubit, SettingsState>(
      listener: (context, state) {
        if (state.successMessage != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.successMessage!),
              backgroundColor: AppColors.primary,
              duration: const Duration(seconds: 3),
            ),
          );
        }
        if (state.error != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.error!),
              backgroundColor: Theme.of(context).colorScheme.error,
              duration: const Duration(seconds: 4),
            ),
          );
        }
      },
      builder: (context, state) {
        final isMobile = MediaQuery.of(context).size.width < 768;
        final isAdmin = context.watch<AppCubit>().isAdmin;

        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppHeader(
            title: l10n.tr('settings'),
            subtitle: isAdmin
                ? 'Store configuration, tax rates, users, roles & system backups'
                : 'Reset your login PIN or password & configure receipt printer',
            actions: [
              IconButton(
                onPressed: state.loading ? null : () => context.read<SettingsCubit>().load(),
                icon: const Icon(TablerIcons.refresh, color: AppColors.textPrimary),
                tooltip: 'Refresh',
              ),
              IconButton(
                onPressed: () => context.read<AppCubit>().logout(),
                icon: const Icon(TablerIcons.logout, color: AppColors.error),
                tooltip: 'Logout',
              ),
            ],
          ),
          body: state.loading && state.backups.isEmpty && state.users.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: AppLoadingSkeleton(count: 6),
                )
              : ListView(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    _SettingsSubTabs(
                      selectedTab: state.selectedTab,
                      isAdmin: isAdmin,
                      onTabSelected: (idx) => context.read<SettingsCubit>().selectTab(idx),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (!isAdmin)
                      switch (state.selectedTab) {
                        1 => _ThermalPrinterSection(state: state),
                        _ => _EmployeePinResetSection(loading: state.loading),
                      }
                    else
                      switch (state.selectedTab) {
                        0 => _BusinessProfileSection(state: state, isMobile: isMobile),
                        1 => _InvoiceAndSystemSection(state: state),
                        2 => _ThermalPrinterSection(state: state),
                        3 => _BackupAndRestoreSection(state: state, isMobile: isMobile),
                        4 => _AccessManagementSection(state: state, isMobile: isMobile),
                        5 => _PermissionMatrixAndAuditSection(state: state, isMobile: isMobile),
                        6 => const _InvoiceManagementSection(),
                        _ => const SizedBox.shrink(),
                      },
                  ],
                ),
        );
      },
    );
  }
}

class _SettingsSubTabs extends StatelessWidget {
  const _SettingsSubTabs({
    required this.selectedTab,
    required this.isAdmin,
    required this.onTabSelected,
  });

  final int selectedTab;
  final bool isAdmin;
  final ValueChanged<int> onTabSelected;

  @override
  Widget build(BuildContext context) {
    final tabs = isAdmin
        ? [
            (0, 'Business Profile & Brand', AppIcons.bank),
            (1, 'Invoice & System Config', AppIcons.invoice),
            (2, 'SSEZNIK2POS 58mm Printer', AppIcons.print),
            (3, 'Backup & Restore', AppIcons.download),
            (4, 'Staff & Access Control', AppIcons.userPlus),
            (5, 'Permission Matrix & Audit', AppIcons.receipt),
            (6, 'Delete Invoices', TablerIcons.fileX),
          ]
        : [
            (0, 'Reset PIN / Password', TablerIcons.key),
            (1, 'SSEZNIK2POS 58mm Printer', AppIcons.print),
          ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: tabs.map((t) {
          final isSelected = selectedTab == t.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: ChoiceChip(
              avatar: Icon(
                t.$3,
                size: 16,
                color: isSelected ? AppColors.primary : Colors.grey.shade700,
              ),
              label: Text(
                t.$2,
                style: TextStyle(
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected ? AppColors.primary : Colors.grey.shade800,
                ),
              ),
              selected: isSelected,
              selectedColor: AppColors.primaryContainer.withValues(alpha: 0.4),
              onSelected: (_) => onTabSelected(t.$1),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// TAB 0: BUSINESS PROFILE & BRAND
// ---------------------------------------------------------------------------
class _BusinessProfileSection extends StatefulWidget {
  const _BusinessProfileSection({required this.state, this.isMobile = false});

  final SettingsState state;
  final bool isMobile;

  @override
  State<_BusinessProfileSection> createState() => _BusinessProfileSectionState();
}

class _BusinessProfileSectionState extends State<_BusinessProfileSection> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _taglineCtrl;
  late final TextEditingController _gstinCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _stateCtrl;
  late final TextEditingController _stateCodeCtrl;
  late final TextEditingController _footerCtrl;
  late final TextEditingController _prefixCtrl;
  late String _logoPath;

  @override
  void initState() {
    super.initState();
    final prof = widget.state.businessProfile;
    _nameCtrl = TextEditingController(text: prof.businessName);
    _taglineCtrl = TextEditingController(text: prof.businessSlogan);
    _gstinCtrl = TextEditingController(text: prof.gstin);
    _addressCtrl = TextEditingController(text: prof.address);
    _phoneCtrl = TextEditingController(text: prof.phone);
    _emailCtrl = TextEditingController(text: prof.email);
    _stateCtrl = TextEditingController(text: prof.state);
    _stateCodeCtrl = TextEditingController(text: prof.stateCode);
    _footerCtrl = TextEditingController(text: prof.invoiceFooter);
    _prefixCtrl = TextEditingController(text: prof.invoicePrefix);
    _logoPath = prof.logoPath;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _taglineCtrl.dispose();
    _gstinCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _stateCtrl.dispose();
    _stateCodeCtrl.dispose();
    _footerCtrl.dispose();
    _prefixCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickLogoImage() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(source: ImageSource.gallery, maxWidth: 800, imageQuality: 90);
      if (picked == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final ext = p.extension(picked.path).isNotEmpty ? p.extension(picked.path) : '.png';
      final dest = File(p.join(dir.path, 'darvi_custom_logo$ext'));
      await File(picked.path).copy(dest.path);
      if (!mounted) return;
      setState(() => _logoPath = dest.path);
      final updated = widget.state.businessProfile.copyWith(logoPath: dest.path);
      context.read<SettingsCubit>().updateBusinessProfile(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Receipt logo updated')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to upload logo: $e')),
        );
      }
    }
  }

  Widget _buildLogoPreview({double height = 42}) {
    if (_logoPath.isNotEmpty && !_logoPath.startsWith('assets/') && File(_logoPath).existsSync()) {
      return Image.file(File(_logoPath), height: height, fit: BoxFit.contain);
    }
    return Image.asset(
      _logoPath.startsWith('assets/') ? _logoPath : 'assets/darvi_logo.png',
      height: height,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => const Icon(AppIcons.bank, size: 32, color: AppColors.primary),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Card(
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: widget.isMobile
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _buildLogoPreview(height: 36),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              widget.state.businessProfile.businessName,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.state.businessProfile.businessSlogan,
                        style: const TextStyle(fontStyle: FontStyle.italic, color: Colors.grey, fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 6),
                      AppBadge.success(label: 'GST: ${widget.state.businessProfile.gstin}'),
                    ],
                  )
                : Row(
                    children: [
                      _buildLogoPreview(height: 48),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.state.businessProfile.businessName,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                            ),
                            Text(
                              widget.state.businessProfile.businessSlogan,
                              style: const TextStyle(fontStyle: FontStyle.italic, color: Colors.grey, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      AppBadge.success(label: 'GST: ${widget.state.businessProfile.gstin}'),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          elevation: 0.5,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Corporate Profile, Logo & Receipt Fields', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Container(
                      width: 72,
                      height: 52,
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Center(child: _buildLogoPreview(height: 40)),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(TablerIcons.upload, size: 16),
                            label: const Text('Upload Receipt Logo'),
                            onPressed: _pickLogoImage,
                          ),
                          if (_logoPath != 'assets/darvi_logo.png')
                            TextButton(
                              onPressed: () {
                                setState(() => _logoPath = 'assets/darvi_logo.png');
                                final updated = widget.state.businessProfile.copyWith(logoPath: 'assets/darvi_logo.png');
                                context.read<SettingsCubit>().updateBusinessProfile(updated);
                              },
                              child: const Text('Reset Default'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(controller: _nameCtrl, label: 'Company / Business Name'),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: _taglineCtrl, label: 'Tagline / Slogan'),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: _prefixCtrl, label: 'Invoice Prefix (e.g. DARVI-)'),
                const SizedBox(height: AppSpacing.sm),
                if (widget.isMobile) ...[
                  AppTextField(controller: _gstinCtrl, label: 'GSTIN Registration'),
                  const SizedBox(height: AppSpacing.sm),
                  AppTextField(controller: _stateCodeCtrl, label: 'State Code'),
                  const SizedBox(height: AppSpacing.sm),
                  AppTextField(controller: _stateCtrl, label: 'State of Registration'),
                  const SizedBox(height: AppSpacing.sm),
                  AppTextField(controller: _phoneCtrl, label: 'Helpline / Phone'),
                ] else ...[
                  Row(
                    children: [
                      Expanded(child: AppTextField(controller: _gstinCtrl, label: 'GSTIN Registration')),
                      const SizedBox(width: AppSpacing.sm),
                      SizedBox(width: 120, child: AppTextField(controller: _stateCodeCtrl, label: 'State Code')),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    children: [
                      Expanded(child: AppTextField(controller: _stateCtrl, label: 'State of Registration')),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(child: AppTextField(controller: _phoneCtrl, label: 'Helpline / Phone')),
                    ],
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: _emailCtrl, label: 'Official Email'),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: _addressCtrl, label: 'Registered Office Address', maxLines: 2),
                const SizedBox(height: AppSpacing.sm),
                AppTextField(controller: _footerCtrl, label: 'Receipt Footer Slogan / Notice', maxLines: 2),
                const SizedBox(height: AppSpacing.lg),
                AppButton.primary(
                  label: 'Save Business Profile',
                  icon: AppIcons.check,
                  loading: widget.state.loading,
                  onPressed: () {
                    final updated = widget.state.businessProfile.copyWith(
                      logoPath: _logoPath,
                      businessName: _nameCtrl.text.trim(),
                      businessSlogan: _taglineCtrl.text.trim(),
                      invoicePrefix: _prefixCtrl.text.trim(),
                      gstin: _gstinCtrl.text.trim(),
                      address: _addressCtrl.text.trim(),
                      phone: _phoneCtrl.text.trim(),
                      email: _emailCtrl.text.trim(),
                      state: _stateCtrl.text.trim(),
                      stateCode: _stateCodeCtrl.text.trim(),
                      invoiceFooter: _footerCtrl.text.trim(),
                    );
                    context.read<SettingsCubit>().updateBusinessProfile(updated);
                    final currentAppSettings = context.read<AppCubit>().state.settings;
                    context.read<AppCubit>().updateSettings(
                      currentAppSettings.copyWith(
                        storeName: updated.businessName,
                        receiptHeader: '${updated.address}\nGSTIN: ${updated.gstin} | Ph: ${updated.phone}',
                        receiptFooter: '${updated.businessSlogan}\n${updated.invoiceFooter}',
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          elevation: 0.5,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(AppIcons.receipt, size: 18, color: AppColors.primary),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Live Receipt UI Preview (58mm)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _nameCtrl,
                  builder: (_, __, ___) => ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _addressCtrl,
                    builder: (_, __, ___) => ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _gstinCtrl,
                      builder: (_, __, ___) => ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _phoneCtrl,
                        builder: (_, __, ___) => ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _taglineCtrl,
                          builder: (_, __, ___) => ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _footerCtrl,
                            builder: (_, __, ___) => PosThermalReceiptPreview(
                              saleDetail: _buildSampleReceiptDetail(),
                              cashierName: 'Nursery Staff',
                              customerName: 'Hubli Farmers Association',
                              logoPath: _logoPath,
                              storeName: _nameCtrl.text.trim().isNotEmpty ? _nameCtrl.text.trim() : 'Darvi Group Agri Tech',
                              address: _addressCtrl.text.trim(),
                              gstin: _gstinCtrl.text.trim(),
                              phone: _phoneCtrl.text.trim(),
                              slogan: _taglineCtrl.text.trim(),
                              footerText: _footerCtrl.text.trim(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// TAB 1: INVOICE & SYSTEM CONFIGURATION
// ---------------------------------------------------------------------------
class _InvoiceAndSystemSection extends StatefulWidget {
  const _InvoiceAndSystemSection({required this.state});

  final SettingsState state;

  @override
  State<_InvoiceAndSystemSection> createState() => _InvoiceAndSystemSectionState();
}

class _InvoiceAndSystemSectionState extends State<_InvoiceAndSystemSection> {
  late final TextEditingController _storeNameCtrl;
  late final TextEditingController _currencyCtrl;
  late final TextEditingController _taxRateCtrl;
  late final TextEditingController _prefixCtrl;
  late final TextEditingController _suffixCtrl;
  late final TextEditingController _termsCtrl;
  late bool _taxEnabled;
  late bool _allowNegative;
  late String _language;
  late String _roundOffMode;

  @override
  void initState() {
    super.initState();
    final s = widget.state.appSettings;
    final p = widget.state.businessProfile;
    _storeNameCtrl = TextEditingController(text: s.storeName);
    _currencyCtrl = TextEditingController(text: s.currency);
    _taxRateCtrl = TextEditingController(text: (s.taxRate * 100).toStringAsFixed(1));
    _prefixCtrl = TextEditingController(text: p.invoicePrefix);
    _suffixCtrl = TextEditingController(text: p.invoiceSuffix);
    _termsCtrl = TextEditingController(text: p.paymentTerms);
    _taxEnabled = s.taxEnabled;
    _allowNegative = s.allowNegativeStock;
    _language = s.language;
    _roundOffMode = p.roundOffMode;
  }

  @override
  void dispose() {
    _storeNameCtrl.dispose();
    _currencyCtrl.dispose();
    _taxRateCtrl.dispose();
    _prefixCtrl.dispose();
    _suffixCtrl.dispose();
    _termsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Invoice, Taxation & POS Preferences', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: AppSpacing.md),
            AppTextField(controller: _storeNameCtrl, label: 'Store Name (POS Header)'),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(child: AppTextField(controller: _currencyCtrl, label: 'Currency Symbol / Code (₹, INR)')),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: AppTextField(controller: _taxRateCtrl, label: 'Default Tax Rate (%)', keyboardType: TextInputType.number)),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(child: AppTextField(controller: _prefixCtrl, label: 'Invoice Prefix (e.g. DARVI-)')),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: AppTextField(controller: _suffixCtrl, label: 'Invoice Suffix (Optional)')),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            AppTextField(controller: _termsCtrl, label: 'Default Payment Terms (e.g. Immediate, 30 Days)'),
            const SizedBox(height: AppSpacing.md),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Enable Automated Tax Calculations (GST)', style: TextStyle(fontWeight: FontWeight.w500)),
              subtitle: const Text('Calculate CGST, SGST, IGST on sales invoices and purchases'),
              value: _taxEnabled,
              onChanged: (val) => setState(() => _taxEnabled = val),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Allow Negative Inventory Stock', style: TextStyle(fontWeight: FontWeight.w500)),
              subtitle: const Text('Permit sales at checkout even if registered stock is 0'),
              value: _allowNegative,
              onChanged: (val) => setState(() => _allowNegative = val),
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Language & Localization', style: TextStyle(fontWeight: FontWeight.w500)),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        initialValue: _language,
                        decoration: const InputDecoration(border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                        items: const [
                          DropdownMenuItem(value: 'en', child: Text('English')),
                          DropdownMenuItem(value: 'kn', child: Text('Kannada')),
                          DropdownMenuItem(value: 'ar', child: Text('Arabic')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _language = v);
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Invoice Round-off Mode', style: TextStyle(fontWeight: FontWeight.w500)),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        initialValue: _roundOffMode,
                        decoration: const InputDecoration(border: OutlineInputBorder(), contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                        items: const [
                          DropdownMenuItem(value: 'none', child: Text('No Round-off (Exact decimals)')),
                          DropdownMenuItem(value: 'nearest_one', child: Text('Nearest ₹1 (Commercial)')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _roundOffMode = v);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton.primary(
              label: 'Save Invoice & System Preferences',
              icon: AppIcons.check,
              loading: widget.state.loading,
              onPressed: () {
                final ratePercent = double.tryParse(_taxRateCtrl.text.trim()) ?? 14.0;
                final updatedSettings = widget.state.appSettings.copyWith(
                  storeName: _storeNameCtrl.text.trim(),
                  currency: _currencyCtrl.text.trim(),
                  taxRate: ratePercent / 100.0,
                  taxEnabled: _taxEnabled,
                  allowNegativeStock: _allowNegative,
                  language: _language,
                );
                final updatedProfile = widget.state.businessProfile.copyWith(
                  invoicePrefix: _prefixCtrl.text.trim(),
                  invoiceSuffix: _suffixCtrl.text.trim(),
                  paymentTerms: _termsCtrl.text.trim(),
                  roundOffMode: _roundOffMode,
                );

                final cubit = context.read<SettingsCubit>();
                cubit.updateAppSettings(updatedSettings);
                cubit.updateBusinessProfile(updatedProfile);
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// TAB 2: SSEZNIK2POS 58MM BLUETOOTH THERMAL PRINTER
// ---------------------------------------------------------------------------
class _ThermalPrinterSection extends StatelessWidget {
  const _ThermalPrinterSection({required this.state});

  final SettingsState state;

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 820;
    final statusTone = switch (state.printerStatus) {
      BluetoothPrinterStatus.connected => AppBadgeTone.success,
      BluetoothPrinterStatus.connecting => AppBadgeTone.info,
      BluetoothPrinterStatus.error => AppBadgeTone.error,
      _ => AppBadgeTone.neutral,
    };

    final devicesCard = Card(
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Paired Bluetooth Devices', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: AppSpacing.sm),
            if (state.pairedDevices.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
                child: AppEmptyState(
                  title: 'No Bluetooth paired devices found',
                  message: 'Ensure Bluetooth is ON and SSEZNIK2POS is paired in OS settings.',
                  icon: AppIcons.bluetooth,
                ),
              )
            else
              ...state.pairedDevices.map((d) {
                final isConnected = state.connectedPrinterAddress == d.address;
                return ListTile(
                  dense: true,
                  leading: const Icon(AppIcons.print),
                  title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(d.address),
                  trailing: isConnected
                      ? const AppBadge.success(label: 'CONNECTED')
                      : OutlinedButton(
                          onPressed: () => context.read<SettingsCubit>().connectPrinter(d.address),
                          child: const Text('Connect'),
                        ),
                );
              }),
          ],
        ),
      ),
    );

    final previewCard = Card(
      color: const Color(0xFFFAFAFA),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(AppIcons.receipt, size: 16, color: AppColors.primary),
                SizedBox(width: 6),
                Text('58mm Thermal Receipt Preview', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            PosThermalReceiptPreview(
              saleDetail: _buildSampleReceiptDetail(),
              cashierName: 'Nursery Staff',
              customerName: 'Hubli Farmers Association',
              logoPath: state.businessProfile.logoPath,
              storeName: state.businessProfile.businessName,
              address: state.businessProfile.address,
              gstin: state.businessProfile.gstin,
              phone: state.businessProfile.phone,
              slogan: state.businessProfile.businessSlogan,
              footerText: state.businessProfile.invoiceFooter,
            ),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          elevation: 0.5,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                const Icon(AppIcons.bluetooth, size: 28, color: Colors.blue),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'SSEZNIK2POS Thermal Printer (58mm)',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      Text(
                        state.connectedPrinterAddress != null
                            ? 'Connected to ${state.connectedPrinterAddress}'
                            : 'Bluetooth Classic SPP (UUID 00001101-0000-1000-8000-00805F9B34FB)',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                AppBadge(
                  label: state.printerStatus.name.toUpperCase(),
                  tone: statusTone,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            AppButton.outlined(
              label: 'Scan / Discover Paired Devices',
              icon: AppIcons.refresh,
              loading: state.isScanningDevices,
              onPressed: () => context.read<SettingsCubit>().scanBluetoothPrinters(),
            ),
            AppButton.primary(
              label: 'Print ESC/POS Self-Test',
              icon: AppIcons.print,
              loading: state.loading,
              onPressed: () => context.read<SettingsCubit>().testPrint(),
            ),
            if (state.printerStatus == BluetoothPrinterStatus.connected)
              AppButton.outlined(
                label: 'Disconnect',
                onPressed: () => context.read<SettingsCubit>().disconnectPrinter(),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (isMobile) ...[
          devicesCard,
          const SizedBox(height: AppSpacing.md),
          previewCard,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: devicesCard),
              const SizedBox(width: AppSpacing.md),
              Expanded(flex: 2, child: previewCard),
            ],
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// TAB 3: BACKUP & DISASTER RECOVERY
// ---------------------------------------------------------------------------
class _BackupAndRestoreSection extends StatelessWidget {
  const _BackupAndRestoreSection({required this.state, required this.isMobile});

  final SettingsState state;
  final bool isMobile;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          elevation: 0.5,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                const Icon(AppIcons.stock, size: 28, color: AppColors.primary),
                const SizedBox(width: AppSpacing.md),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Database Backup & Integrity Protection', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      Text('Exports complete Drift SQLite schema, products, inventory, accounts, and sales with SHA-256 validation.', style: TextStyle(fontSize: 12, color: Colors.grey)),
                    ],
                  ),
                ),
                AppButton.primary(
                  label: 'Create Instant Backup',
                  icon: AppIcons.download,
                  loading: state.loading,
                  onPressed: () => context.read<SettingsCubit>().createBackup(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Backup History & Safe Restores (${state.backups.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: AppSpacing.sm),
                if (state.backups.isEmpty)
                  const AppEmptyState(
                    title: 'No backup archives yet',
                    message: 'Click "Create Instant Backup" above to generate a secure recovery snapshot.',
                    icon: AppIcons.stock,
                  )
                else if (isMobile)
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: state.backups.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, idx) {
                      final b = state.backups[idx];
                      return ListTile(
                        dense: true,
                        title: Text(b.filename, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${AppFormatters.shortDate(b.createdAt)} • ${b.recordCount} records • ${(b.fileSize / 1024).toStringAsFixed(1)} KB'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(AppIcons.check, size: 18),
                              tooltip: 'Verify SHA-256',
                              onPressed: () => context.read<SettingsCubit>().validateBackup(b.filePath),
                            ),
                            IconButton(
                              icon: const Icon(AppIcons.share, size: 18),
                              tooltip: 'Share Backup File',
                              onPressed: () => context.read<SettingsCubit>().shareBackup(b.filePath),
                            ),
                            IconButton(
                              icon: const Icon(TablerIcons.rotateRectangle, color: Colors.red, size: 18),
                              tooltip: 'Restore Backup',
                              onPressed: () => _showRestoreConfirmDialog(context, b),
                            ),
                          ],
                        ),
                      );
                    },
                  )
                else
                  AppDataTable<BackupRecord>(
                    minWidth: 700,
                    columns: [
                      AppDataColumn<BackupRecord>(
                        title: 'Filename',
                        cellBuilder: (ctx, b, idx) => Text(b.filename, style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      AppDataColumn<BackupRecord>(
                        title: 'Created Date',
                        cellBuilder: (ctx, b, idx) => Text(AppFormatters.shortDate(b.createdAt)),
                      ),
                      AppDataColumn<BackupRecord>(
                        title: 'Records',
                        numeric: true,
                        cellBuilder: (ctx, b, idx) => Text('${b.recordCount} rows'),
                      ),
                      AppDataColumn<BackupRecord>(
                        title: 'File Size',
                        numeric: true,
                        cellBuilder: (ctx, b, idx) => Text('${(b.fileSize / 1024).toStringAsFixed(1)} KB'),
                      ),
                      AppDataColumn<BackupRecord>(
                        title: 'Integrity Status',
                        cellBuilder: (ctx, b, idx) => const AppBadge.success(label: 'SHA-256 OK'),
                      ),
                      AppDataColumn<BackupRecord>(
                        title: 'Actions',
                        cellBuilder: (ctx, b, idx) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton.icon(
                              onPressed: () => context.read<SettingsCubit>().validateBackup(b.filePath),
                              icon: const Icon(AppIcons.check, size: 14),
                              label: const Text('Verify'),
                            ),
                            TextButton.icon(
                              onPressed: () => context.read<SettingsCubit>().shareBackup(b.filePath),
                              icon: const Icon(AppIcons.share, size: 14),
                              label: const Text('Share'),
                            ),
                            TextButton.icon(
                              onPressed: () => _showRestoreConfirmDialog(context, b),
                              icon: const Icon(TablerIcons.rotateRectangle, color: Colors.red, size: 14),
                              label: const Text('Restore', style: TextStyle(color: Colors.red)),
                            ),
                          ],
                        ),
                      ),
                    ],
                    items: state.backups,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showRestoreConfirmDialog(BuildContext context, BackupRecord backup) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(TablerIcons.alertTriangle, color: Colors.red),
            SizedBox(width: 8),
            Text('Confirm Database Restore'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Are you sure you want to restore from ${backup.filename}?'),
            const SizedBox(height: 8),
            const Text(
              'WARNING: This operation will overwrite current operational tables with snapshot records. Ensure you create a current backup before proceeding.',
              style: TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<SettingsCubit>().restoreBackup(backup.filePath);
            },
            child: const Text('Proceed with Restore'),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// TAB 4: USERS & ACCESS CONTROL (ACCESS MANAGEMENT)
// ---------------------------------------------------------------------------
class _AccessManagementSection extends StatelessWidget {
  const _AccessManagementSection({required this.state, required this.isMobile});

  final SettingsState state;
  final bool isMobile;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.primaryContainer.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: const Row(
            children: [
              Icon(AppIcons.userPlus, size: 18, color: AppColors.primary),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Employees are created in Staff Directory (Employees). Manage their login roles, active status, and PINs here.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                _RoleFilterChip(label: 'All Roles', isSelected: state.selectedUserRoleFilter == null, onTap: () => context.read<SettingsCubit>().filterUsers(roleFilter: '')),
                _RoleFilterChip(label: 'Admin', isSelected: state.selectedUserRoleFilter == 'admin', onTap: () => context.read<SettingsCubit>().filterUsers(roleFilter: 'admin')),
                _RoleFilterChip(label: 'Nursery Employee', isSelected: state.selectedUserRoleFilter == 'cashier', onTap: () => context.read<SettingsCubit>().filterUsers(roleFilter: 'cashier')),
              ],
            ),
            AppButton.primary(
              label: 'Add Employee',
              icon: AppIcons.add,
              onPressed: () => context.go('/employees'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('User Directory (${state.filteredUsers.length} staff accounts)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: AppSpacing.sm),
                if (state.filteredUsers.isEmpty)
                  const AppEmptyState(
                    title: 'No users found',
                    message: 'No users match the active role filter or search query.',
                    icon: AppIcons.user,
                  )
                else if (isMobile)
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: state.filteredUsers.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, idx) {
                      final u = state.filteredUsers[idx];
                      return ListTile(
                        dense: true,
                        title: Text(u.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('@${u.username} • ${u.phone} • ${u.userRole.displayName}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch.adaptive(
                              value: u.isActive,
                              onChanged: (val) => context.read<SettingsCubit>().toggleUserActive(u.id, val),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (action) {
                                if (action == 'edit') {
                                  _showEditUserDialog(context, u);
                                } else if (action == 'reset') {
                                  _showResetCredentialsDialog(context, u);
                                }
                              },
                              itemBuilder: (ctx) => [
                                const PopupMenuItem(value: 'edit', child: Text('Edit User')),
                                const PopupMenuItem(value: 'reset', child: Text('Reset Password/PIN')),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  )
                else
                  AppDataTable<UserModel>(
                    minWidth: 750,
                    columns: [
                      AppDataColumn<UserModel>(
                        title: 'Full Name',
                        cellBuilder: (ctx, u, idx) => Text(u.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      AppDataColumn<UserModel>(
                        title: 'Username',
                        cellBuilder: (ctx, u, idx) => Text('@${u.username}'),
                      ),
                      AppDataColumn<UserModel>(
                        title: 'Role',
                        cellBuilder: (ctx, u, idx) => AppBadge(
                          label: u.userRole.displayName,
                          tone: u.userRole == UserRole.admin ? AppBadgeTone.error : AppBadgeTone.info,
                        ),
                      ),
                      AppDataColumn<UserModel>(
                        title: 'Phone / Contact',
                        cellBuilder: (ctx, u, idx) => Text(u.phone),
                      ),
                      AppDataColumn<UserModel>(
                        title: 'Status',
                        cellBuilder: (ctx, u, idx) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppBadge(
                              label: u.isActive ? 'Active' : 'Disabled',
                              tone: u.isActive ? AppBadgeTone.success : AppBadgeTone.neutral,
                            ),
                            const SizedBox(width: 4),
                            Switch.adaptive(
                              value: u.isActive,
                              onChanged: (val) => context.read<SettingsCubit>().toggleUserActive(u.id, val),
                            ),
                          ],
                        ),
                      ),
                      AppDataColumn<UserModel>(
                        title: 'Actions',
                        cellBuilder: (ctx, u, idx) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton.icon(
                              onPressed: () => _showEditUserDialog(context, u),
                              icon: const Icon(AppIcons.edit, size: 14),
                              label: const Text('Edit'),
                            ),
                            TextButton.icon(
                              onPressed: () => _showResetCredentialsDialog(context, u),
                              icon: const Icon(AppIcons.clock, size: 14),
                              label: const Text('Reset PIN'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    items: state.filteredUsers,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showEditUserDialog(BuildContext context, UserModel user) {
    final nameCtrl = TextEditingController(text: user.name);
    final phoneCtrl = TextEditingController(text: user.phone);
    final emailCtrl = TextEditingController(text: user.email ?? '');
    UserRole selectedRole = UserRoleX.selectableRoles.contains(user.userRole)
        ? user.userRole
        : UserRole.cashier;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: Text('Edit Staff Access: ${user.username}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppTextField(controller: nameCtrl, label: 'Full Name'),
              const SizedBox(height: 8),
              AppTextField(controller: phoneCtrl, label: 'Phone Number'),
              const SizedBox(height: 8),
              AppTextField(controller: emailCtrl, label: 'Email'),
              const SizedBox(height: 8),
              DropdownButtonFormField<UserRole>(
                initialValue: selectedRole,
                decoration: const InputDecoration(labelText: 'Assigned Role', border: OutlineInputBorder()),
                items: UserRoleX.selectableRoles.map((r) => DropdownMenuItem(value: r, child: Text(r.displayName))).toList(),
                onChanged: (v) {
                  if (v != null) setDialogState(() => selectedRole = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogCtx);
                final updated = user.copyWith(
                  name: nameCtrl.text.trim(),
                  phone: phoneCtrl.text.trim(),
                  email: emailCtrl.text.trim().isEmpty ? null : emailCtrl.text.trim(),
                  role: selectedRole.value,
                );
                context.read<SettingsCubit>().updateUser(user: updated);
              },
              child: const Text('Save Changes'),
            ),
          ],
        ),
      ),
    );
  }

  void _showResetCredentialsDialog(BuildContext context, UserModel user) {
    final passwordCtrl = TextEditingController();
    final pinCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reset Credentials: @${user.username}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppTextField(controller: passwordCtrl, label: 'New Password (Optional)', obscureText: true),
            const SizedBox(height: 8),
            AppTextField(
              controller: pinCtrl,
              label: 'New PIN or Password (Optional)',
              hint: 'Digits or password (min 4 chars)',
              keyboardType: TextInputType.visiblePassword,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.read<SettingsCubit>().resetCredentials(
                id: user.id,
                newPassword: passwordCtrl.text.trim().isEmpty ? null : passwordCtrl.text.trim(),
                newPin: pinCtrl.text.trim().isEmpty ? null : pinCtrl.text.trim(),
              );
            },
            child: const Text('Update Credentials'),
          ),
        ],
      ),
    );
  }
}

class _RoleFilterChip extends StatelessWidget {
  const _RoleFilterChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
      selected: isSelected,
      selectedColor: AppColors.primaryContainer,
      onSelected: (_) => onTap(),
    );
  }
}

// ---------------------------------------------------------------------------
// TAB 5: PERMISSION MATRIX & AUDIT LOG
// ---------------------------------------------------------------------------
class _PermissionMatrixAndAuditSection extends StatelessWidget {
  const _PermissionMatrixAndAuditSection({required this.state, required this.isMobile});

  final SettingsState state;
  final bool isMobile;

  @override
  Widget build(BuildContext context) {
    final modules = PermissionModule.values;
    final actions = PermissionAction.values;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          elevation: 0.5,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                isMobile
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Role-Based Access Control (RBAC) Matrix', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.xs,
                            children: UserRoleX.selectableRoles.map((r) {
                              final isSel = state.selectedMatrixRole == r;
                              return ChoiceChip(
                                label: Text(r.displayName, style: TextStyle(fontSize: 11.5, fontWeight: isSel ? FontWeight.bold : FontWeight.normal)),
                                selected: isSel,
                                selectedColor: AppColors.primaryContainer,
                                onSelected: (_) => context.read<SettingsCubit>().selectMatrixRole(r),
                              );
                            }).toList(),
                          ),
                        ],
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text('Role-Based Access Control (RBAC) Matrix', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          ),
                          Wrap(
                            spacing: AppSpacing.xs,
                            children: UserRoleX.selectableRoles.map((r) {
                              final isSel = state.selectedMatrixRole == r;
                              return ChoiceChip(
                                label: Text(r.displayName, style: TextStyle(fontSize: 11.5, fontWeight: isSel ? FontWeight.bold : FontWeight.normal)),
                                selected: isSel,
                                selectedColor: AppColors.primaryContainer,
                                onSelected: (_) => context.read<SettingsCubit>().selectMatrixRole(r),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                const SizedBox(height: AppSpacing.sm),
                const Text('Green checkmarks denote sanctioned operations under Darvi security enforcement.', style: TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: AppSpacing.md),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columnSpacing: 18,
                    headingRowColor: WidgetStateProperty.all(AppColors.primaryContainer.withValues(alpha: 0.3)),
                    columns: [
                      const DataColumn(label: Text('Module / System', style: TextStyle(fontWeight: FontWeight.bold))),
                      ...actions.map((a) => DataColumn(label: Text(a.name.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)))),
                    ],
                    rows: modules.map((m) {
                      return DataRow(
                        cells: [
                          DataCell(Text(m.displayName, style: const TextStyle(fontWeight: FontWeight.w500))),
                          ...actions.map((a) {
                            final allowed = PermissionMatrix.can(state.selectedMatrixRole, m, a);
                            return DataCell(
                              Center(
                                child: allowed
                                    ? const Icon(AppIcons.check, color: Colors.green, size: 18)
                                    : const Icon(TablerIcons.x, color: Colors.grey, size: 16),
                              ),
                            );
                          }),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Card(
          elevation: 0.5,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('User Activity & Security Audit Trail (${state.activityLogs.length} events)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: AppSpacing.sm),
                if (state.activityLogs.isEmpty)
                  const AppEmptyState(
                    title: 'No activity logs logged',
                    message: 'User authentication, settings changes, and backups will be logged here.',
                    icon: AppIcons.receipt,
                  )
                else if (isMobile)
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: state.activityLogs.take(20).length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, idx) {
                      final l = state.activityLogs[idx];
                      return ListTile(
                        dense: true,
                        title: Text('${l.username} • ${l.action}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${l.details}\n${AppFormatters.shortDate(l.createdAt)}'),
                        trailing: AppBadge(label: l.module.toUpperCase(), tone: AppBadgeTone.info),
                      );
                    },
                  )
                else
                  AppDataTable<UserActivityLog>(
                    minWidth: 700,
                    columns: [
                      AppDataColumn<UserActivityLog>(
                        title: 'Timestamp',
                        cellBuilder: (ctx, l, idx) => Text(AppFormatters.shortDate(l.createdAt)),
                      ),
                      AppDataColumn<UserActivityLog>(
                        title: 'User',
                        cellBuilder: (ctx, l, idx) => Text(l.username, style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      AppDataColumn<UserActivityLog>(
                        title: 'Module',
                        cellBuilder: (ctx, l, idx) => AppBadge(label: l.module.toUpperCase(), tone: AppBadgeTone.neutral),
                      ),
                      AppDataColumn<UserActivityLog>(
                        title: 'Action',
                        cellBuilder: (ctx, l, idx) => Text(l.action, style: const TextStyle(fontWeight: FontWeight.w500)),
                      ),
                      AppDataColumn<UserActivityLog>(
                        title: 'Details',
                        cellBuilder: (ctx, l, idx) => Text(l.details),
                      ),
                    ],
                    items: state.activityLogs.take(30).toList(),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

SaleDetailView _buildSampleReceiptDetail() {
  final now = DateTime.now();
  return SaleDetailView(
    sale: SaleView(
      id: 0,
      invoiceNo: 'DARVI-1001',
      createdAt: now,
      customerId: null,
      subtotal: 1220.00,
      discountTotal: 0.0,
      taxTotal: 61.00,
      cgstTotal: 30.50,
      sgstTotal: 30.50,
      total: 1281.00,
      paid: 1281.00,
      changeAmount: 0.0,
      paymentMethod: PaymentMethod.cash,
      status: SaleStatus.completed,
    ),
    items: const [
      SaleItemView(
        id: 1,
        saleId: 0,
        productId: 1,
        nameSnapshot: 'Red Sandalwood Sapling',
        costSnapshot: 150.0,
        priceSnapshot: 220.0,
        qty: 2,
        discount: 0.0,
        lineTotal: 440.0,
      ),
      SaleItemView(
        id: 2,
        saleId: 0,
        productId: 2,
        nameSnapshot: 'Tissue Culture Banana G9',
        costSnapshot: 25.0,
        priceSnapshot: 38.0,
        qty: 2,
        discount: 0.0,
        lineTotal: 76.0,
      ),
      SaleItemView(
        id: 3,
        saleId: 0,
        productId: 3,
        nameSnapshot: 'Drip Irrigation Emitter Kit',
        costSnapshot: 240.0,
        priceSnapshot: 352.0,
        qty: 2,
        discount: 0.0,
        lineTotal: 704.0,
      ),
    ],
  );
}

class _InvoiceManagementSection extends StatefulWidget {
  const _InvoiceManagementSection();

  @override
  State<_InvoiceManagementSection> createState() => _InvoiceManagementSectionState();
}

class _InvoiceManagementSectionState extends State<_InvoiceManagementSection> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _loading = true;
  bool _deleting = false;
  List<SaleSummary> _invoices = [];

  @override
  void initState() {
    super.initState();
    _loadInvoices();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInvoices() async {
    setState(() => _loading = true);
    try {
      final deps = AppScope.of(context);
      final list = await deps.salesRepository.getInvoices();
      if (mounted) {
        setState(() {
          _invoices = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load invoices: $e')),
        );
      }
    }
  }

  Future<void> _confirmAndDeleteInvoice(SaleSummary inv) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(TablerIcons.alertTriangle, color: AppColors.error),
            SizedBox(width: 8),
            Expanded(child: Text('Delete Invoice & All Sales Data?')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You are about to permanently delete invoice ${inv.invoiceNo} (${AppFormatters.money(inv.total)}).',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.errorContainer,
                borderRadius: AppRadii.md,
                border: Border.all(color: AppColors.error.withValues(alpha: 0.4)),
              ),
              child: const Text(
                'ALL sales data related to this bill (line items, payments, ledger entries, employee incentive claims, and stock movements) will be permanently deleted from the local database and Supabase. Product stock quantities will be restored, and all dashboards & employee screens will update immediately.',
                style: TextStyle(fontSize: 12.5, color: AppColors.error),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            icon: const Icon(TablerIcons.trash, size: 16),
            label: const Text('Delete Bill & Sales Data'),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      final deps = AppScope.of(context);
      await deps.salesRepository.deleteInvoiceCompletely(
        inv.id,
        callerRole: context.read<AppCubit>().currentRole,
      );
      await _loadInvoices();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Deleted ${inv.invoiceNo} and all related sales data.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _invoices.where((inv) {
      if (q.isEmpty) return true;
      return inv.invoiceNo.toLowerCase().contains(q) ||
          inv.paymentMethod.value.toLowerCase().contains(q) ||
          inv.status.value.toLowerCase().contains(q);
    }).toList();

    return AppCard.bordered(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(TablerIcons.fileX, color: AppColors.error),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Admin Invoice Deletion',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh Invoices',
                  onPressed: _loading || _deleting ? null : _loadInvoices,
                  icon: const Icon(TablerIcons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Permanently remove test or mistaken invoices along with all related line items, payments, ledger entries, and employee incentive claims.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: AppSpacing.md),
            AppSearchField(
              controller: _searchCtrl,
              hint: 'Search by invoice number or payment mode...',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_loading || _deleting)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (filtered.isEmpty)
              const AppEmptyState(
                icon: TablerIcons.receiptOff,
                title: 'No invoices found',
                message: 'No matching sales invoices exist in the database.',
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, idx) {
                  final inv = filtered[idx];
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: AppRadii.md,
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                inv.invoiceNo,
                                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${AppFormatters.shortDate(inv.createdAt)} • ${inv.paymentMethod.displayName} • ${inv.status.value.toUpperCase()}',
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          AppFormatters.money(inv.total),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Delete Invoice & Related Sales Data',
                          icon: const Icon(TablerIcons.trash, color: AppColors.error),
                          onPressed: () => _confirmAndDeleteInvoice(inv),
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// EMPLOYEE SELF-SERVICE: RESET PIN / PASSWORD
// ---------------------------------------------------------------------------
class _EmployeePinResetSection extends StatefulWidget {
  const _EmployeePinResetSection({required this.loading});

  final bool loading;

  @override
  State<_EmployeePinResetSection> createState() => _EmployeePinResetSectionState();
}

class _EmployeePinResetSectionState extends State<_EmployeePinResetSection> {
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _localError;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final current = _currentCtrl.text.trim();
    final next = _newCtrl.text.trim();
    final confirm = _confirmCtrl.text.trim();

    if (current.isEmpty) {
      setState(() => _localError = 'Please enter your current PIN or password.');
      return;
    }
    if (next.length < 4) {
      setState(() => _localError = 'New PIN or password must be at least 4 characters.');
      return;
    }
    if (next != confirm) {
      setState(() => _localError = 'New PIN / password and confirmation do not match.');
      return;
    }

    setState(() => _localError = null);

    final session = context.read<AppCubit>().state.session;
    final ok = await context.read<SettingsCubit>().changeOwnPin(
          employeeId: session?.userId,
          employeeCode: session?.username,
          currentPin: current,
          newPin: next,
        );

    if (ok && mounted) {
      _currentCtrl.clear();
      _newCtrl.clear();
      _confirmCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AppCubit>().state.session;
    final displayName = session?.displayName ?? 'Employee';
    final code = session?.username ?? '-';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(TablerIcons.key, color: AppColors.primary, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Reset Login PIN / Password',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '$displayName (@$code)',
                            style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryContainer.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: const Text(
                    'You can set either a numeric PIN (e.g. 4–6 digits) or a custom password (minimum 4 characters). Changes sync to the database immediately for your next login.',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: _currentCtrl,
                  label: 'Current PIN / Password',
                  hint: 'Enter your current PIN or password',
                  obscureText: _obscureCurrent,
                  keyboardType: TextInputType.visiblePassword,
                  suffixIcon: IconButton(
                    icon: Icon(_obscureCurrent ? TablerIcons.eye : TablerIcons.eyeOff, size: 18),
                    onPressed: () => setState(() => _obscureCurrent = !_obscureCurrent),
                  ),
                ),
                AppTextField(
                  controller: _newCtrl,
                  label: 'New PIN or Password',
                  hint: 'Enter new PIN or password (min 4 chars)',
                  obscureText: _obscureNew,
                  keyboardType: TextInputType.visiblePassword,
                  suffixIcon: IconButton(
                    icon: Icon(_obscureNew ? TablerIcons.eye : TablerIcons.eyeOff, size: 18),
                    onPressed: () => setState(() => _obscureNew = !_obscureNew),
                  ),
                ),
                AppTextField(
                  controller: _confirmCtrl,
                  label: 'Confirm New PIN or Password',
                  hint: 'Re-enter your new PIN or password',
                  obscureText: _obscureConfirm,
                  keyboardType: TextInputType.visiblePassword,
                  suffixIcon: IconButton(
                    icon: Icon(_obscureConfirm ? TablerIcons.eye : TablerIcons.eyeOff, size: 18),
                    onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                ),
                if (_localError != null) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      _localError!,
                      style: const TextStyle(
                        color: AppColors.errorText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                AppButton.primary(
                  label: 'Update PIN / Password',
                  icon: TablerIcons.check,
                  loading: widget.loading,
                  onPressed: widget.loading ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
