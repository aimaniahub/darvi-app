import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/local/db/app_database.dart';
import '../../domain/entities/app_entities.dart';
import '../../domain/repositories/repositories.dart';
import '../config/supabase_config.dart';
import '../models/app_models.dart';

/// Offline-first Supabase sync & realtime monitoring service.
/// Keeps Drift SQLite as the primary local store while streaming live updates
/// for permissions, plant products, employees, attendance, sales, and requests.
class SupabaseSyncService implements SyncService {
  SupabaseSyncService({this.database});

  final AppDatabase? database;
  final List<RealtimeChannel> _channels = [];
  Timer? _hydrateDebounce;

  SupabaseClient? get _client {
    if (!SupabaseConfig.isConfigured) return null;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  static Future<void> initializeIfConfigured() async {
    if (!SupabaseConfig.isConfigured) {
      debugPrint('SupabaseConfig: SUPABASE_ANON_KEY not set; running in offline-first Drift mode.');
      return;
    }
    await Supabase.initialize(
      url: SupabaseConfig.url,
      anonKey: SupabaseConfig.anonKey,
    );
  }

  /// Subscribe to live Postgres changes on a table (e.g. `employee_requests`, `sales`, `attendances`).
  RealtimeChannel? subscribeToTable({
    required String table,
    required void Function(PostgresChangePayload payload) onChange,
  }) {
    final client = _client;
    if (client == null) return null;

    final channel = client
        .channel('public:$table')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: table,
          callback: onChange,
        )
        .subscribe();
    return channel;
  }

  Future<void> unsubscribe(RealtimeChannel? channel) async {
    if (channel != null) {
      await _client?.removeChannel(channel);
    }
  }

  /// Hydrate local Drift & RBAC matrix from Supabase and start live realtime listeners.
  Future<void> hydrateAndStartRealtime() async {
    await hydrateFromRemote();
    startRealtimeSync();
  }

  Future<void> hydrateFromRemote() async {
    final client = _client;
    final db = database;
    if (client == null || db == null) return;

    try {
      // 0. Sync Workspace / Business Profile & App Settings
      final wsRow = await client.from('workspaces').select().eq('id', 1).maybeSingle();
      if (wsRow != null) {
        await db.customStatement('''
          UPDATE workspaces
          SET business_name = COALESCE(NULLIF(?, ''), business_name),
              gstin = COALESCE(NULLIF(?, ''), gstin),
              address = COALESCE(NULLIF(?, ''), address),
              phone = COALESCE(NULLIF(?, ''), phone),
              email = COALESCE(NULLIF(?, ''), email),
              state = COALESCE(NULLIF(?, ''), state),
              state_code = COALESCE(NULLIF(?, ''), state_code),
              receipt_slogan = COALESCE(NULLIF(?, ''), receipt_slogan),
              receipt_terms = COALESCE(NULLIF(?, ''), receipt_terms),
              invoice_prefix = COALESCE(NULLIF(?, ''), invoice_prefix),
              logo_path = COALESCE(NULLIF(?, ''), logo_path),
              paper_width_mm = COALESCE(?, paper_width_mm),
              reprint_count = COALESCE(?, reprint_count)
          WHERE id = 1
        ''', [
          wsRow['name']?.toString(),
          wsRow['gstin']?.toString(),
          wsRow['address']?.toString(),
          wsRow['phone']?.toString(),
          wsRow['email']?.toString(),
          wsRow['state']?.toString(),
          wsRow['state_code']?.toString(),
          wsRow['receipt_slogan']?.toString(),
          wsRow['receipt_terms']?.toString(),
          wsRow['invoice_prefix']?.toString(),
          wsRow['logo_path']?.toString(),
          (wsRow['paper_width_mm'] as num?)?.toInt(),
          (wsRow['reprint_count'] as num?)?.toInt(),
        ]);
      }

      final settingsRow = await client.from('app_settings').select().eq('workspace_id', 1).maybeSingle();
      if (settingsRow != null) {
        await db.into(db.appSettings).insertOnConflictUpdate(
              AppSettingsCompanion.insert(
                id: const Value(1),
                storeName: Value(settingsRow['store_name']?.toString() ?? 'Darvi Group Agri Tech'),
                currency: Value(settingsRow['currency']?.toString() ?? 'INR'),
                taxEnabled: Value(settingsRow['tax_enabled'] as bool? ?? true),
                taxRate: Value((settingsRow['tax_rate'] as num?)?.toDouble() ?? 0.05),
                receiptHeader: Value(settingsRow['receipt_header']?.toString() ?? ''),
                receiptFooter: Value(settingsRow['receipt_footer']?.toString() ?? ''),
                language: Value(settingsRow['language']?.toString() ?? 'en'),
                allowNegativeStock: Value(settingsRow['allow_negative_stock'] as bool? ?? false),
                cashierPin: Value(settingsRow['cashier_pin']?.toString() ?? '1234'),
                adminPassword: Value(settingsRow['admin_password']?.toString() ?? 'admin123'),
              ),
            );
      }

      // 1. Sync DB-backed RBAC permissions
      final permRows = await client.from('role_permissions').select().eq('workspace_id', 1);
      if (permRows.isNotEmpty) {
        PermissionMatrix.applyOverrides(List<Map<String, dynamic>>.from(permRows));
      }

      // 2. Sync Plant Categories
      final catRows = await client.from('categories').select().eq('workspace_id', 1);
      final remoteCatIdToLocalId = <int, int>{};
      for (final row in catRows) {
        final name = row['name']?.toString();
        if (name == null || name.isEmpty) continue;
        final existing = await (db.select(db.categories)..where((c) => c.name.equals(name))).getSingleOrNull();
        if (existing != null) {
          remoteCatIdToLocalId[(row['id'] as num).toInt()] = existing.id;
        } else {
          final insertedId = await db.into(db.categories).insert(
                CategoriesCompanion.insert(name: name),
                mode: InsertMode.insertOrIgnore,
              );
          if (insertedId > 0) {
            remoteCatIdToLocalId[(row['id'] as num).toInt()] = insertedId;
          }
        }
      }

      // 3. Sync Plant Products
      final prodRows = await client.from('products').select().eq('workspace_id', 1);
      for (final row in prodRows) {
        final sku = row['sku']?.toString();
        final name = row['name']?.toString();
        if (sku == null || name == null) continue;
        final remoteCatId = (row['category_id'] as num?)?.toInt();
        final localCatId = remoteCatId != null ? remoteCatIdToLocalId[remoteCatId] : null;
        final existing = await (db.select(db.products)..where((p) => p.sku.equals(sku))).getSingleOrNull();
        final companion = ProductsCompanion(
          workspaceId: const Value(1),
          categoryId: Value(localCatId),
          name: Value(name),
          sku: Value(sku),
          barcode: Value(row['barcode']?.toString()),
          cost: Value((row['cost'] as num?)?.toDouble() ?? 0.0),
          price: Value((row['price'] as num?)?.toDouble() ?? 0.0),
          stockQty: Value((row['stock_qty'] as num?)?.toInt() ?? 0),
          lowStockThreshold: Value((row['low_stock_threshold'] as num?)?.toInt() ?? 5),
          unit: Value(row['unit']?.toString() ?? 'sapling'),
          hsnCode: Value(row['hsn_code']?.toString()),
          gstRate: Value((row['gst_rate'] as num?)?.toDouble() ?? 0.0),
          imagePath: Value(row['image_path']?.toString()),
          updatedAt: Value(DateTime.now()),
        );
        if (existing != null) {
          await (db.update(db.products)..where((p) => p.id.equals(existing.id))).write(companion);
        } else {
          await db.into(db.products).insert(companion, mode: InsertMode.insertOrIgnore);
        }
      }

      // 4. Sync Employees & Role Access
      final empRows = await client.from('employees').select().eq('workspace_id', 1);
      final remoteEmpIdToLocalId = <int, int>{};
      for (final row in empRows) {
        final code = row['employee_code']?.toString();
        final name = row['name']?.toString();
        final phone = row['phone']?.toString();
        if (code == null || name == null || phone == null) continue;
        final existing = await (db.select(db.employees)..where((e) => e.employeeCode.equals(code))).getSingleOrNull();
        final rawRole = row['role']?.toString() ?? 'cashier';
        final normalizedRole = rawRole == 'admin' ? 'admin' : 'cashier';
        final companion = EmployeesCompanion(
          workspaceId: const Value(1),
          employeeCode: Value(code),
          name: Value(name),
          phone: Value(phone),
          email: Value(row['email']?.toString()),
          role: Value(normalizedRole),
          designation: Value(row['designation']?.toString() ?? (normalizedRole == 'admin' ? 'Administrator' : 'Nursery Employee')),
          department: Value(row['department']?.toString() ?? 'Nursery'),
          loginPin: Value(row['login_pin']?.toString() ?? '1234'),
          baseSalary: Value((row['base_salary'] as num?)?.toDouble() ?? 0.0),
          isActive: Value(row['is_active'] != false),
        );
        if (existing != null) {
          await (db.update(db.employees)..where((e) => e.id.equals(existing.id))).write(companion);
          remoteEmpIdToLocalId[(row['id'] as num).toInt()] = existing.id;
        } else {
          final insertedId = await db.into(db.employees).insert(companion, mode: InsertMode.insertOrIgnore);
          if (insertedId > 0) {
            remoteEmpIdToLocalId[(row['id'] as num).toInt()] = insertedId;
          }
        }
      }

      // 5. Sync Per-Product Incentive Rules
      final ruleRows = await client.from('incentive_rules').select().eq('workspace_id', 1);
      final remoteProdIdToSku = <int, String>{
        for (final p in prodRows)
          if (p['id'] != null && p['sku'] != null) (p['id'] as num).toInt(): p['sku'].toString(),
      };
      final localProds = await db.select(db.products).get();
      final skuToLocalProdId = <String, int>{for (final p in localProds) p.sku: p.id};
      for (final row in ruleRows) {
        final name = row['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final remoteProdId = (row['target_product_id'] as num?)?.toInt();
        final sku = remoteProdId != null ? remoteProdIdToSku[remoteProdId] : null;
        final localProdId = sku != null ? skuToLocalProdId[sku] : null;
        final remoteEmpId = (row['employee_id'] as num?)?.toInt();
        final localEmpId = remoteEmpId != null ? remoteEmpIdToLocalId[remoteEmpId] : null;
        final existing = await db.customSelect(
          'SELECT id FROM incentive_rules WHERE workspace_id = 1 AND name = ? LIMIT 1',
          variables: [Variable.withString(name)],
          readsFrom: {},
        ).getSingleOrNull();
        final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        if (existing == null) {
          await db.customStatement('''
            INSERT INTO incentive_rules (workspace_id, name, rule_type, threshold_amount, reward_rate, target_product_id, target_category_id, employee_id, is_active, created_at)
            VALUES (1, ?, ?, ?, ?, ?, NULL, ?, ?, ?)
          ''', [
            name,
            row['rule_type']?.toString() ?? 'percentage_revenue',
            (row['threshold_amount'] as num?)?.toDouble() ?? 0.0,
            (row['reward_rate'] as num?)?.toDouble() ?? 0.0,
            localProdId,
            localEmpId,
            row['is_active'] != false ? 1 : 0,
            nowSec,
          ]);
        }
      }

      // 6. Sync Sales & Receipt Line Items (for live cross-device Sales & Receipt History)
      final saleRows = await client.from('sales').select().eq('workspace_id', 1).order('created_at', ascending: false).limit(100);
      for (final row in saleRows) {
        final invoiceNo = row['invoice_no']?.toString();
        if (invoiceNo == null || invoiceNo.isEmpty) continue;
        final existingSale = await (db.select(db.sales)..where((s) => s.invoiceNo.equals(invoiceNo))).getSingleOrNull();
        if (existingSale != null) continue;

        final remoteEmpId = (row['employee_id'] as num?)?.toInt();
        final localEmpId = remoteEmpId != null ? remoteEmpIdToLocalId[remoteEmpId] : null;
        final createdAtRaw = row['created_at']?.toString();
        final createdAt = createdAtRaw != null ? (DateTime.tryParse(createdAtRaw) ?? DateTime.now()) : DateTime.now();

        final localSaleId = await db.into(db.sales).insert(
          SalesCompanion.insert(
            workspaceId: const Value(1),
            invoiceNo: invoiceNo,
            employeeId: Value(localEmpId),
            subtotal: (row['subtotal'] as num?)?.toDouble() ?? 0.0,
            discountTotal: (row['discount_total'] as num?)?.toDouble() ?? 0.0,
            taxTotal: (row['tax_total'] as num?)?.toDouble() ?? 0.0,
            total: (row['total'] as num?)?.toDouble() ?? 0.0,
            paid: (row['paid'] as num?)?.toDouble() ?? 0.0,
            changeAmount: (row['change_amount'] as num?)?.toDouble() ?? 0.0,
            paymentMethod: row['payment_method']?.toString() ?? 'cash',
            status: row['status']?.toString() ?? 'completed',
            createdAt: Value(createdAt),
          ),
          mode: InsertMode.insertOrIgnore,
        );

        if (localSaleId > 0 && row['id'] != null) {
          final remoteSaleId = (row['id'] as num).toInt();
          final itemRows = await client.from('sale_items').select().eq('sale_id', remoteSaleId);
          for (final item in itemRows) {
            final remoteProdId = (item['product_id'] as num?)?.toInt();
            final sku = remoteProdId != null ? remoteProdIdToSku[remoteProdId] : null;
            final localProdId = (sku != null ? skuToLocalProdId[sku] : null) ?? localProds.firstOrNull?.id;
            if (localProdId == null) continue;
            await db.into(db.saleItems).insert(
              SaleItemsCompanion.insert(
                saleId: localSaleId,
                productId: localProdId,
                nameSnapshot: item['name_snapshot']?.toString() ?? 'Plant Item',
                costSnapshot: (item['cost_snapshot'] as num?)?.toDouble() ?? 0.0,
                priceSnapshot: (item['price_snapshot'] as num?)?.toDouble() ?? 0.0,
                qty: (item['qty'] as num?)?.toInt() ?? 1,
                discount: Value((item['discount'] as num?)?.toDouble() ?? 0.0),
                lineTotal: (item['line_total'] as num?)?.toDouble() ?? 0.0,
              ),
            );
          }
        }
      }
    } catch (e) {
      debugPrint('Supabase hydrateFromRemote skipped: $e');
    }
  }

  void startRealtimeSync() {
    if (_client == null || _channels.isNotEmpty) return;

    const watchedTables = [
      'role_permissions',
      'products',
      'categories',
      'employees',
      'attendances',
      'leave_requests',
      'sales',
      'employee_requests',
      'incentive_claims',
    ];

    for (final table in watchedTables) {
      final ch = subscribeToTable(
        table: table,
        onChange: (_) {
          _hydrateDebounce?.cancel();
          _hydrateDebounce = Timer(const Duration(milliseconds: 600), () {
            hydrateFromRemote();
          });
        },
      );
      if (ch != null) {
        _channels.add(ch);
      }
    }
  }

  Future<void> dispose() async {
    _hydrateDebounce?.cancel();
    for (final ch in _channels) {
      await unsubscribe(ch);
    }
    _channels.clear();
  }

  @override
  Future<void> syncNow() async {
    final client = _client;
    if (client == null) return;
    await client.from('workspaces').select('id').limit(1);
    await hydrateFromRemote();
  }

  /// Best-effort non-blocking upsert of a completed sale & its receipt items to Supabase.
  Future<void> pushSale({
    required String invoiceNo,
    required double subtotal,
    required double discountTotal,
    required double taxTotal,
    required double total,
    required double paid,
    required String paymentMethod,
    String? cashierName,
    int? employeeId,
    String? customerName,
    String? customerPhone,
    String? customerAddress,
    String? receiptText,
    List<SaleItemView> items = const [],
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('workspaces').upsert({'id': 1, 'name': 'Darvi Group Agri Tech'});
      final saleRes = await client
          .from('sales')
          .upsert({
            'workspace_id': 1,
            'invoice_no': invoiceNo,
            'employee_id': employeeId,
            'cashier_name': cashierName,
            if (customerName != null) 'customer_name': customerName,
            if (customerPhone != null && customerPhone.isNotEmpty) 'customer_phone': customerPhone,
            if (customerAddress != null && customerAddress.isNotEmpty) 'customer_address': customerAddress,
            if (receiptText != null) 'receipt_text': receiptText,
            'subtotal': subtotal,
            'discount_total': discountTotal,
            'tax_total': taxTotal,
            'total': total,
            'paid': paid,
            'payment_method': paymentMethod,
            'status': 'completed',
          }, onConflict: 'invoice_no')
          .select('id')
          .maybeSingle();

      final remoteSaleId = (saleRes?['id'] as num?)?.toInt();
      if (remoteSaleId != null && items.isNotEmpty) {
        final existingItems = await client.from('sale_items').select('id').eq('sale_id', remoteSaleId);
        if (existingItems.isEmpty) {
          await client.from('sale_items').insert(
            items
                .map((it) => {
                      'sale_id': remoteSaleId,
                      'product_id': it.productId,
                      'name_snapshot': it.nameSnapshot,
                      'cost_snapshot': it.costSnapshot,
                      'price_snapshot': it.priceSnapshot,
                      'qty': it.qty,
                      'discount': it.discount,
                      'line_total': it.lineTotal,
                    })
                .toList(),
          );
        }
      }
    } catch (e) {
      debugPrint('Supabase pushSale skipped: $e');
    }
  }

  Future<void> pushAttendance({
    required int employeeId,
    required String attendanceDate,
    String? checkInIso,
    String? checkOutIso,
    required String status,
    double workingHours = 8.0,
    bool isLate = false,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('attendances').upsert({
        'workspace_id': 1,
        'employee_id': employeeId,
        'attendance_date': attendanceDate,
        if (checkInIso != null) 'check_in': checkInIso,
        if (checkOutIso != null) 'check_out': checkOutIso,
        'status': status,
        'working_hours': workingHours,
        'is_late': isLate,
      }, onConflict: 'employee_id,attendance_date');
    } catch (e) {
      debugPrint('Supabase pushAttendance skipped: $e');
    }
  }

  Future<void> pushIncentiveRule(IncentiveRuleModel rule) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('incentive_rules').upsert({
        if (rule.id > 0) 'id': rule.id,
        'workspace_id': rule.workspaceId,
        'name': rule.name,
        'rule_type': rule.ruleType,
        'threshold_amount': rule.thresholdAmount,
        'reward_rate': rule.rewardRate,
        'target_product_id': rule.targetProductId,
        'target_category_id': rule.targetCategoryId,
        'employee_id': rule.employeeId,
        'is_active': rule.isActive,
      });
    } catch (e) {
      debugPrint('Supabase pushIncentiveRule skipped: $e');
    }
  }

  Future<void> deleteIncentiveRuleRemote(int ruleId) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('incentive_rules').delete().eq('id', ruleId);
    } catch (e) {
      debugPrint('Supabase deleteIncentiveRuleRemote skipped: $e');
    }
  }

  Future<void> pushIncentiveClaim({
    required int employeeId,
    required int saleId,
    required double amount,
    required String description,
    String status = 'approved',
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('incentive_claims').insert({
        'workspace_id': 1,
        'employee_id': employeeId,
        'sale_id': saleId,
        'amount': amount,
        'description': description,
        'status': status,
        'processed_at': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      debugPrint('Supabase pushIncentiveClaim skipped: $e');
    }
  }

  Future<void> pushEmployee(EmployeeModel employee) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('workspaces').upsert({'id': 1, 'name': 'Darvi Group Agri Tech'});
      await client.from('employees').upsert({
        'workspace_id': employee.workspaceId,
        'employee_code': employee.employeeCode.trim(),
        'name': employee.name.trim(),
        'phone': employee.phone.trim(),
        if (employee.email != null && employee.email!.trim().isNotEmpty) 'email': employee.email!.trim(),
        'role': employee.role,
        'designation': employee.designation,
        'department': employee.department,
        'login_pin': employee.loginPin.trim(),
        'base_salary': employee.baseSalary,
        'is_active': employee.isActive,
        if (employee.shiftId != null) 'shift_id': employee.shiftId,
      }, onConflict: 'employee_code');
    } catch (e) {
      debugPrint('Supabase pushEmployee skipped: $e');
    }
  }

  Future<void> deleteEmployeeRemote(String employeeCode) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('employees').delete().eq('employee_code', employeeCode.trim());
    } catch (e) {
      debugPrint('Supabase deleteEmployeeRemote skipped: $e');
    }
  }

  Future<void> pushCustomer({
    required String name,
    required String phone,
    String? address,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('workspaces').upsert({'id': 1, 'name': 'Darvi Group Agri Tech'});
      final existing = await client
          .from('customers')
          .select('id')
          .eq('workspace_id', 1)
          .eq('phone', phone.trim())
          .maybeSingle();
      if (existing != null) {
        await client.from('customers').update({
          'name': name.trim(),
          if (address != null && address.trim().isNotEmpty) 'address': address.trim(),
        }).eq('id', existing['id']);
      } else {
        await client.from('customers').insert({
          'workspace_id': 1,
          'name': name.trim(),
          'phone': phone.trim(),
          if (address != null && address.trim().isNotEmpty) 'address': address.trim(),
        });
      }
    } catch (e) {
      debugPrint('Supabase pushCustomer skipped: $e');
    }
  }

  Future<void> pushBusinessProfile(BusinessProfileModel profile) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('workspaces').upsert({
        'id': profile.workspaceId,
        'name': profile.businessName.trim(),
        'gstin': profile.gstin.trim(),
        'address': profile.address.trim(),
        'phone': profile.phone.trim(),
        'email': profile.email.trim(),
        'state': profile.state.trim(),
        'state_code': profile.stateCode.trim(),
        'receipt_slogan': profile.businessSlogan.trim(),
        'receipt_terms': profile.invoiceFooter.trim(),
        'invoice_prefix': profile.invoicePrefix.trim(),
        'logo_path': profile.logoPath.trim(),
        'paper_width_mm': profile.paperWidthMm,
        'reprint_count': profile.reprintCount,
      });
    } catch (e) {
      debugPrint('Supabase pushBusinessProfile skipped: $e');
    }
  }

  Future<void> pushAppSettings(AppSettingsModel settings) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('app_settings').upsert({
        'id': 1,
        'workspace_id': 1,
        'store_name': settings.storeName.trim(),
        'currency': settings.currency.trim(),
        'tax_enabled': settings.taxEnabled,
        'tax_rate': settings.taxRate,
        'receipt_header': settings.receiptHeader,
        'receipt_footer': settings.receiptFooter,
        'language': settings.language,
        'allow_negative_stock': settings.allowNegativeStock,
        'cashier_pin': settings.cashierPin,
        'admin_password': settings.adminPassword,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (e) {
      debugPrint('Supabase pushAppSettings skipped: $e');
    }
  }
}
