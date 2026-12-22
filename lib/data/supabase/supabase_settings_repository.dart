import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_exception.dart';
import '../../core/models/app_models.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseSettingsRepository implements SettingsRepository {
  SupabaseClient get _sb => SupabaseClientProvider.client;
  int _workspaceId = 1;

  @override
  Future<AppSettingsModel> getSettings() async {
    if (!SupabaseClientProvider.isAuthenticated) {
      return AppSettingsModel.fallback;
    }
    final res = await _sb.rpc('get_workspace_settings');
    final list = res is List ? res : const [];
    if (list.isEmpty) return AppSettingsModel.fallback;
    final r = Map<String, dynamic>.from(list.first as Map);
    _workspaceId = (r['workspace_id'] as num?)?.toInt() ?? 1;
    return AppSettingsModel(
      storeName: r['store_name']?.toString() ?? 'Darvi Group Agri Tech',
      currency: r['currency']?.toString() ?? 'INR',
      taxEnabled: r['tax_enabled'] == true,
      taxRate: (r['tax_rate'] as num?)?.toDouble() ?? 0.14,
      receiptHeader: r['receipt_header']?.toString() ?? '',
      receiptFooter: r['receipt_footer']?.toString() ?? '',
      language: r['language']?.toString() ?? 'en',
      allowNegativeStock: r['allow_negative_stock'] == true,
      cashierPin: '',
      adminPassword: '',
    );
  }

  @override
  Future<void> updateSettings(AppSettingsModel settings) async {
    await _sb.from('app_settings').update({
      'store_name': settings.storeName,
      'currency': settings.currency,
      'tax_enabled': settings.taxEnabled,
      'tax_rate': settings.taxRate,
      'receipt_header': settings.receiptHeader,
      'receipt_footer': settings.receiptFooter,
      'language': settings.language,
      'allow_negative_stock': settings.allowNegativeStock,
      if (settings.adminPassword.trim().isNotEmpty)
        'admin_password': settings.adminPassword.trim(),
      if (settings.cashierPin.trim().isNotEmpty)
        'cashier_pin': settings.cashierPin.trim(),
    }).eq('workspace_id', _workspaceId);
  }

  @override
  Future<BusinessProfileModel> getBusinessProfile({int workspaceId = 1}) async {
    final r = await _sb
        .from('workspaces')
        .select()
        .eq('id', workspaceId)
        .maybeSingle();
    if (r == null) {
      return BusinessProfileModel.defaultDarvi;
    }
    return BusinessProfileModel(
      workspaceId: (r['id'] as num).toInt(),
      businessName: r['name']?.toString() ?? 'Darvi Group Agri Tech',
      logoPath: r['logo_path']?.toString() ?? 'assets/darvi_logo.png',
      address: r['address']?.toString() ?? '',
      phone: r['phone']?.toString() ?? '',
      email: r['email']?.toString() ?? '',
      gstin: r['gstin']?.toString() ?? '',
      state: r['state']?.toString() ?? 'Karnataka',
      stateCode: r['state_code']?.toString() ?? '29',
      invoiceFooter: r['receipt_terms']?.toString() ?? '',
      businessSlogan: r['receipt_slogan']?.toString() ?? '',
      currency: r['currency']?.toString() ?? 'INR',
      invoicePrefix: r['invoice_prefix']?.toString() ?? 'DARVI-',
      invoiceSuffix: r['invoice_suffix']?.toString() ?? '',
      paperWidthMm: (r['paper_width_mm'] as num?)?.toInt() ?? 58,
      reprintCount: (r['reprint_count'] as num?)?.toInt() ?? 1,
      paymentTerms: r['payment_terms']?.toString() ?? 'Immediate',
      roundOffMode: r['round_off_mode']?.toString() ?? 'nearest_one',
    );
  }

  @override
  Future<void> updateBusinessProfile(BusinessProfileModel profile) async {
    await _sb.from('workspaces').update({
      'name': profile.businessName,
      'gstin': profile.gstin,
      'phone': profile.phone,
      'email': profile.email,
      'address': profile.address,
      'state': profile.state,
      'state_code': profile.stateCode,
      'receipt_slogan': profile.businessSlogan,
      'receipt_terms': profile.invoiceFooter,
      'invoice_prefix': profile.invoicePrefix,
      'invoice_suffix': profile.invoiceSuffix,
      'logo_path': profile.logoPath,
      'paper_width_mm': profile.paperWidthMm,
      'reprint_count': profile.reprintCount,
      'payment_terms': profile.paymentTerms,
      'round_off_mode': profile.roundOffMode,
    }).eq('id', profile.workspaceId);
  }

  @override
  Future<BackupRecord> createBackup({int workspaceId = 1}) async {
    final res = await _sb.rpc('create_cloud_backup_snapshot');
    final r = Map<String, dynamic>.from(res as Map);
    return BackupRecord(
      id: (r['id'] as num).toInt(),
      workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
      filename: r['file_name']?.toString() ?? '',
      filePath: r['file_name']?.toString() ?? '',
      fileSize: (r['file_size_bytes'] as num?)?.toInt() ?? 0,
      recordCount: (r['record_count'] as num?)?.toInt() ?? 0,
      checksum: r['checksum']?.toString() ?? '',
      status: r['status']?.toString() ?? 'valid',
      createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  @override
  Future<List<BackupRecord>> getBackupHistory({int workspaceId = 1}) async {
    final rows = await _sb
        .from('backup_records')
        .select()
        .eq('workspace_id', workspaceId)
        .order('id', ascending: false);
    return rows.map<BackupRecord>((r) {
      return BackupRecord(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        filename: r['file_name']?.toString() ?? '',
        filePath: r['file_name']?.toString() ?? '',
        fileSize: (r['file_size_bytes'] as num?)?.toInt() ?? 0,
        recordCount: (r['record_count'] as num?)?.toInt() ?? 0,
        checksum: r['checksum']?.toString() ?? '',
        status: r['status']?.toString() ?? 'valid',
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
      );
    }).toList();
  }

  @override
  Future<bool> validateBackup(String filePath) async {
    if (filePath.trim().isEmpty) return false;
    final row = await _sb
        .from('backup_records')
        .select('status, checksum')
        .eq('file_name', filePath.trim())
        .maybeSingle();
    if (row == null) return false;
    return row['status']?.toString() == 'valid' &&
        (row['checksum']?.toString().isNotEmpty ?? false);
  }

  @override
  Future<bool> restoreBackup(String filePath, {int workspaceId = 1}) async {
    throw AppException('Local SQLite restore is disabled. Supabase is the authoritative database.');
  }
}
