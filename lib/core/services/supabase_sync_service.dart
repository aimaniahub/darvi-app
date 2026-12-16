import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/local/db/app_database.dart';
import '../../domain/entities/app_entities.dart';
import '../../domain/repositories/repositories.dart';
import '../config/supabase_config.dart';
import '../models/app_models.dart';

part 'supabase_sync_extensions.dart';

/// Offline-first Supabase sync & realtime monitoring service.
/// Keeps Drift SQLite as the primary local store while streaming live updates
/// for permissions, plant products, employees, attendance, sales, and requests.
class SupabaseSyncService implements SyncService {
  SupabaseSyncService({this.database}) {
    if (database != null) {
      _activeInstance = this;
    }
  }

  final AppDatabase? database;
  final List<RealtimeChannel> _channels = [];
  Timer? _hydrateDebounce;
  bool _isHydrating = false;

  static SupabaseSyncService? _activeInstance;
  static final StreamController<String> _tableChangesController =
      StreamController<String>.broadcast();

  /// Stream of table names (`products`, `categories`, `sales`, `all`, etc.)
  /// emitted whenever remote data is hydrated or a realtime event arrives.
  static Stream<String> get onTableChanged => _tableChangesController.stream;

  static void notifyLocalChange(String table) {
    if (!_tableChangesController.isClosed) {
      _tableChangesController.add(table);
    }
  }

  /// Trigger an immediate remote hydration on the active sync instance.
  static Future<void> refreshFromRemoteNow() async {
    await _activeInstance?.hydrateFromRemote();
  }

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
    if (client == null || db == null || _isHydrating) return;
    _isHydrating = true;
    _activeInstance ??= this;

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
      final remoteCatNames = <String>{};
      for (final row in catRows) {
        final name = row['name']?.toString();
        if (name == null || name.isEmpty) continue;
        remoteCatNames.add(name);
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

      // 3. Sync Plant Products (including extended fields & remote deletions)
      final prodRows = await client.from('products').select().eq('workspace_id', 1);
      final remoteSkus = <String>{};
      final remoteProdIdToLocalId = <int, int>{};
      for (final row in prodRows) {
        final sku = row['sku']?.toString();
        final name = row['name']?.toString();
        if (sku == null || name == null) continue;
        remoteSkus.add(sku);
        final remoteCatId = (row['category_id'] as num?)?.toInt();
        final localCatId = remoteCatId != null ? remoteCatIdToLocalId[remoteCatId] : null;
        final existing = await (db.select(db.products)..where((p) => p.sku.equals(sku))).getSingleOrNull();
        final priceVal = (row['price'] as num?)?.toDouble() ?? 0.0;
        final companion = ProductsCompanion(
          workspaceId: const Value(1),
          categoryId: Value(localCatId),
          name: Value(name),
          sku: Value(sku),
          barcode: Value(row['barcode']?.toString()),
          cost: Value((row['cost'] as num?)?.toDouble() ?? 0.0),
          price: Value(priceVal),
          stockQty: Value((row['stock_qty'] as num?)?.toInt() ?? 0),
          lowStockThreshold: Value((row['low_stock_threshold'] as num?)?.toInt() ?? 5),
          unit: Value(row['unit']?.toString() ?? 'sapling'),
          notes: Value(row['notes']?.toString()),
          hsnCode: Value(row['hsn_code']?.toString()),
          gstRate: Value((row['gst_rate'] as num?)?.toDouble() ?? 0.0),
          imagePath: Value(row['image_path']?.toString()),
          updatedAt: Value(DateTime.now()),
        );
        int localProdId;
        if (existing != null) {
          await (db.update(db.products)..where((p) => p.id.equals(existing.id))).write(companion);
          localProdId = existing.id;
        } else {
          localProdId = await db.into(db.products).insert(companion, mode: InsertMode.insertOrIgnore);
        }
        if (localProdId > 0) {
          if (row['id'] != null) remoteProdIdToLocalId[(row['id'] as num).toInt()] = localProdId;
          final isActiveVal = row['is_active'] != false ? 1 : 0;
          final mrpVal = (row['mrp'] as num?)?.toDouble() ?? priceVal;
          final brandVal = row['brand']?.toString();
          try {
            await db.customStatement(
              'UPDATE products SET is_active = ?, mrp = ?, brand = ? WHERE id = ?',
              [isActiveVal, mrpVal, brandVal, localProdId],
            );
          } catch (_) {}
        }
      }

      // Remove local products that were deleted from Supabase
      final allLocalProducts = await (db.select(db.products)..where((p) => p.workspaceId.equals(1))).get();
      for (final lp in allLocalProducts) {
        if (!remoteSkus.contains(lp.sku)) {
          await _deleteOrDeactivateLocalProduct(db, lp.id);
        }
      }

      // Remove local categories deleted from Supabase (if no local products reference them)
      if (remoteCatNames.isNotEmpty) {
        final allLocalCats = await db.select(db.categories).get();
        for (final lc in allLocalCats) {
          if (!remoteCatNames.contains(lc.name)) {
            final assigned = await (db.select(db.products)..where((p) => p.categoryId.equals(lc.id))).get();
            if (assigned.isEmpty) {
              await (db.delete(db.categories)..where((c) => c.id.equals(lc.id))).go();
            }
          }
        }
      }

      // 4. Sync Employees & Role Access
      final empRows = await client.from('employees').select().eq('workspace_id', 1);
      final remoteEmpIdToLocalId = <int, int>{};
      final remoteEmpCodes = <String>{};
      for (final row in empRows) {
        final code = row['employee_code']?.toString();
        final name = row['name']?.toString();
        final phone = row['phone']?.toString();
        if (code == null || name == null || phone == null) continue;
        remoteEmpCodes.add(code);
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
      // Deactivate local-only seeded employees not present or inactive in Supabase
      if (remoteEmpCodes.isNotEmpty) {
        await db.customStatement(
          "UPDATE employees SET is_active = 0 WHERE employee_code IN ('CSH001', 'MGR001') AND employee_code NOT IN (${remoteEmpCodes.map((_) => '?').join(',')})",
          remoteEmpCodes.toList(),
        );
      }

      // 4b. Sync Customers & Suppliers
      final custRows = await client.from('customers').select().eq('workspace_id', 1);
      final remoteCustIdToLocalId = <int, int>{};
      for (final row in custRows) {
        final name = row['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final phone = row['phone']?.toString();
        final existing = phone != null && phone.isNotEmpty
            ? await (db.select(db.customers)..where((c) => c.phone.equals(phone))).getSingleOrNull()
            : await (db.select(db.customers)..where((c) => c.name.equals(name))).getSingleOrNull();
        final companion = CustomersCompanion(
          workspaceId: const Value(1),
          name: Value(name),
          phone: Value(phone),
          gstin: Value(row['gstin']?.toString()),
          address: Value(row['address']?.toString()),
          notes: Value(row['notes']?.toString()),
          balance: Value((row['balance'] as num?)?.toDouble() ?? 0.0),
        );
        if (existing != null) {
          await (db.update(db.customers)..where((c) => c.id.equals(existing.id))).write(companion);
          if (row['id'] != null) remoteCustIdToLocalId[(row['id'] as num).toInt()] = existing.id;
        } else {
          final insertedId = await db.into(db.customers).insert(companion, mode: InsertMode.insertOrIgnore);
          if (insertedId > 0 && row['id'] != null) {
            remoteCustIdToLocalId[(row['id'] as num).toInt()] = insertedId;
          }
        }
      }

      final supRows = await client.from('suppliers').select().eq('workspace_id', 1);
      for (final row in supRows) {
        final name = row['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final phone = row['phone']?.toString();
        final existing = await (db.select(db.suppliers)..where((s) => s.name.equals(name))).getSingleOrNull();
        final companion = SuppliersCompanion(
          workspaceId: const Value(1),
          name: Value(name),
          phone: Value(phone),
          gstin: Value(row['gstin']?.toString()),
          address: Value(row['address']?.toString()),
          balance: Value((row['balance'] as num?)?.toDouble() ?? 0.0),
        );
        if (existing != null) {
          await (db.update(db.suppliers)..where((s) => s.id.equals(existing.id))).write(companion);
        } else {
          await db.into(db.suppliers).insert(companion, mode: InsertMode.insertOrIgnore);
        }
      }

      // 4c. Sync Public Holidays
      try {
        final holidayRows = await client.from('holidays').select().eq('workspace_id', 1);
        for (final row in holidayRows) {
          final name = row['name']?.toString() ?? '';
          final dateStr = row['holiday_date']?.toString() ?? '';
          if (name.isEmpty || dateStr.isEmpty) continue;
          final normalizedDate = dateStr.length >= 10 ? dateStr.substring(0, 10) : dateStr;
          final isOptional = row['is_optional'] == true ? 1 : 0;
          final existing = await db.customSelect(
            'SELECT id FROM holidays WHERE workspace_id = 1 AND date = ? LIMIT 1',
            variables: [Variable.withString(normalizedDate)],
          ).getSingleOrNull();
          if (existing != null) {
            await db.customStatement(
              'UPDATE holidays SET name = ?, is_optional = ? WHERE id = ?',
              [name, isOptional, existing.data['id']],
            );
          } else {
            final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
            await db.customStatement(
              'INSERT INTO holidays (workspace_id, name, date, is_optional, created_at) VALUES (1, ?, ?, ?, ?)',
              [name, normalizedDate, isOptional, nowSeconds],
            );
          }
        }
      } catch (e) {
        debugPrint('Supabase holiday sync skipped: $e');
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
        int? localEmpId = remoteEmpId != null ? remoteEmpIdToLocalId[remoteEmpId] : null;
        final remoteCashierName = row['cashier_name']?.toString();
        if (localEmpId == null && remoteCashierName != null && remoteCashierName.trim().isNotEmpty) {
          final matchedEmp = await (db.select(db.employees)
                ..where((e) => e.name.equals(remoteCashierName.trim())))
              .getSingleOrNull();
          localEmpId = matchedEmp?.id;
        }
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
        if (localSaleId > 0 && remoteCashierName != null && remoteCashierName.trim().isNotEmpty) {
          await db.customStatement(
            'UPDATE sales SET cashier_name = ? WHERE id = ?',
            [remoteCashierName.trim(), localSaleId],
          );
        }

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

      // 7. Sync Employee Requests (Bill & Quotation approvals)
      final reqRows = await client.from('employee_requests').select().eq('workspace_id', 1).order('created_at', ascending: false).limit(100);
      for (final row in reqRows) {
        final refNo = row['title']?.toString() ?? '';
        if (refNo.isEmpty) continue;
        final existing = await db.customSelect(
          'SELECT id FROM employee_requests WHERE reference_no = ? LIMIT 1',
          variables: [Variable.withString(refNo)],
          readsFrom: {},
        ).getSingleOrNull();
        final createdAtMs = _parseIsoToMs(row['created_at']);
        final reviewedAtMs = row['reviewed_at'] != null ? _parseIsoToMs(row['reviewed_at']) : null;
        if (existing != null) {
          await db.customStatement(
            'UPDATE employee_requests SET status = ?, admin_note = ?, reviewed_at = ? WHERE id = ?',
            [row['status']?.toString() ?? 'pending', row['review_note']?.toString(), reviewedAtMs, existing.data['id']],
          );
        } else {
          await db.customStatement('''
            INSERT INTO employee_requests (
              request_type, reference_no, employee_name, customer_name,
              payload_json, total_amount, status, admin_note, created_at, reviewed_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''', [
            row['request_type']?.toString() ?? 'bill',
            refNo,
            row['employee_name']?.toString() ?? 'Employee',
            row['description']?.toString() ?? 'Walk-in Customer',
            row['payload_json']?.toString() ?? '{}',
            (row['amount'] as num?)?.toDouble() ?? 0.0,
            row['status']?.toString() ?? 'pending',
            row['review_note']?.toString(),
            createdAtMs,
            reviewedAtMs,
          ]);
        }
      }

      // 8. Sync Attendances & Leave Requests
      final attRows = await client.from('attendances').select().eq('workspace_id', 1).order('attendance_date', ascending: false).limit(200);
      for (final row in attRows) {
        final remoteEmpId = (row['employee_id'] as num?)?.toInt();
        final localEmpId = remoteEmpId != null ? remoteEmpIdToLocalId[remoteEmpId] : null;
        final attDate = row['attendance_date']?.toString() ?? '';
        if (localEmpId == null || attDate.isEmpty) continue;
        final existing = await db.customSelect(
          'SELECT id FROM attendances WHERE employee_id = ? AND attendance_date = ? LIMIT 1',
          variables: [Variable.withInt(localEmpId), Variable.withString(attDate)],
          readsFrom: {},
        ).getSingleOrNull();
        if (existing == null) {
          await db.customStatement('''
            INSERT INTO attendances (workspace_id, employee_id, attendance_date, check_in, check_out, status, working_hours, is_late)
            VALUES (1, ?, ?, ?, ?, ?, ?, ?)
          ''', [
            localEmpId,
            attDate,
            row['check_in'] != null ? _parseIsoToSec(row['check_in']) : null,
            row['check_out'] != null ? _parseIsoToSec(row['check_out']) : null,
            row['status']?.toString() ?? 'present',
            (row['working_hours'] as num?)?.toDouble() ?? 8.0,
            row['is_late'] == true ? 1 : 0,
          ]);
        }
      }

      final leaveRows = await client.from('leave_requests').select().eq('workspace_id', 1).order('created_at', ascending: false).limit(100);
      for (final row in leaveRows) {
        final remoteEmpId = (row['employee_id'] as num?)?.toInt();
        final localEmpId = remoteEmpId != null ? remoteEmpIdToLocalId[remoteEmpId] : null;
        if (localEmpId == null) continue;
        final startDate = _parseIsoToSec(row['start_date']);
        final endDate = _parseIsoToSec(row['end_date']);
        final leaveType = row['leave_type']?.toString() ?? 'casual';
        final existing = await db.customSelect(
          'SELECT id FROM leave_requests WHERE employee_id = ? AND start_date = ? AND leave_type = ? LIMIT 1',
          variables: [Variable.withInt(localEmpId), Variable.withInt(startDate), Variable.withString(leaveType)],
          readsFrom: {},
        ).getSingleOrNull();
        if (existing != null) {
          await db.customStatement(
            'UPDATE leave_requests SET status = ? WHERE id = ?',
            [row['status']?.toString() ?? 'pending', existing.data['id']],
          );
        } else {
          await db.customStatement('''
            INSERT INTO leave_requests (workspace_id, employee_id, leave_type, start_date, end_date, reason, status, created_at)
            VALUES (1, ?, ?, ?, ?, ?, ?, ?)
          ''', [
            localEmpId,
            leaveType,
            startDate,
            endDate,
            row['reason']?.toString() ?? '',
            row['status']?.toString() ?? 'pending',
            _parseIsoToSec(row['created_at']),
          ]);
        }
      }

      // 9. Sync Expenses
      final expRows = await client.from('expenses').select().eq('workspace_id', 1).order('expense_date', ascending: false).limit(100);
      for (final row in expRows) {
        final cat = row['category']?.toString() ?? '';
        final amt = (row['amount'] as num?)?.toDouble() ?? 0.0;
        final expDate = _parseIsoToSec(row['expense_date']);
        if (cat.isEmpty) continue;
        final existing = await db.customSelect(
          'SELECT id FROM expenses WHERE category = ? AND amount = ? AND expense_date = ? LIMIT 1',
          variables: [Variable.withString(cat), Variable.withReal(amt), Variable.withInt(expDate)],
          readsFrom: {},
        ).getSingleOrNull();
        if (existing == null) {
          await db.customStatement('''
            INSERT INTO expenses (workspace_id, category, amount, account_id, payment_method, description, expense_date, created_at)
            VALUES (1, ?, ?, ?, ?, ?, ?, ?)
          ''', [
            cat,
            amt,
            (row['account_id'] as num?)?.toInt(),
            row['payment_method']?.toString() ?? 'cash',
            row['description']?.toString(),
            expDate,
            _parseIsoToSec(row['created_at']),
          ]);
        }
      }

      // 10. Sync CRM Leads
      final leadRows = await client.from('leads').select().eq('workspace_id', 1).order('created_at', ascending: false).limit(100);
      for (final row in leadRows) {
        final name = row['name']?.toString() ?? '';
        final phone = row['phone']?.toString() ?? '';
        if (name.isEmpty || phone.isEmpty) continue;
        final existing = await (db.select(db.leads)..where((l) => l.phone.equals(phone))).getSingleOrNull();
        final remoteEmpId = (row['assigned_employee_id'] as num?)?.toInt();
        final localEmpId = remoteEmpId != null ? remoteEmpIdToLocalId[remoteEmpId] : null;
        final companion = LeadsCompanion(
          workspaceId: const Value(1),
          name: Value(name),
          phone: Value(phone),
          email: Value(row['email']?.toString()),
          source: Value(row['source']?.toString() ?? 'Walk-in'),
          stage: Value(row['status']?.toString() ?? 'new'),
          assignedEmployeeId: Value(localEmpId),
          requirements: Value(row['requirements']?.toString()),
          budget: Value((row['budget'] as num?)?.toDouble() ?? 0.0),
          nextFollowUpDate: Value(row['next_follow_up'] != null ? DateTime.tryParse(row['next_follow_up'].toString()) : null),
          updatedAt: Value(DateTime.now()),
        );
        if (existing != null) {
          await (db.update(db.leads)..where((l) => l.id.equals(existing.id))).write(companion);
        } else {
          await db.into(db.leads).insert(companion, mode: InsertMode.insertOrIgnore);
        }
      }

      // 11. Extended domain tables (accounts, shifts, projects, plots, bookings, quotations, deliveries, payroll, held bills, purchases)
      await _hydrateExtendedFromRemote(
        client,
        db,
        remoteEmpIdToLocalId: remoteEmpIdToLocalId,
        remoteProdIdToLocalId: remoteProdIdToLocalId,
        remoteCustIdToLocalId: remoteCustIdToLocalId,
      );
    } catch (e) {
      debugPrint('Supabase hydrateFromRemote skipped: $e');
    } finally {
      _isHydrating = false;
      notifyLocalChange('all');
    }
  }

  Future<void> _deleteOrDeactivateLocalProduct(AppDatabase db, int localProductId) async {
    try {
      final saleRef = await db.customSelect(
        'SELECT COUNT(*) as c FROM sale_items WHERE product_id = ?',
        variables: [Variable.withInt(localProductId)],
        readsFrom: {},
      ).getSingle();
      final piRef = await db.customSelect(
        'SELECT COUNT(*) as c FROM purchase_invoice_items WHERE product_id = ?',
        variables: [Variable.withInt(localProductId)],
        readsFrom: {},
      ).getSingle();
      final hasRefs = ((saleRef.data['c'] as num?)?.toInt() ?? 0) > 0 ||
          ((piRef.data['c'] as num?)?.toInt() ?? 0) > 0;
      if (hasRefs) {
        await db.customStatement(
          'UPDATE products SET is_active = 0 WHERE id = ?',
          [localProductId],
        );
      } else {
        await db.customStatement('DELETE FROM stock_movements WHERE product_id = ?', [localProductId]);
        await db.customStatement('DELETE FROM product_batches WHERE product_id = ?', [localProductId]);
        await (db.delete(db.products)..where((p) => p.id.equals(localProductId))).go();
      }
    } catch (e) {
      debugPrint('Local product cleanup skipped: $e');
    }
  }

  Future<void> _deleteLocalSaleCompletely(
    AppDatabase db,
    int saleId,
    String invoiceNo,
  ) async {
    try {
      await db.transaction(() async {
        await db.customStatement('DELETE FROM incentive_claims WHERE sale_id = ?', [saleId]);
        await db.customStatement(
          "DELETE FROM payments WHERE reference_type = 'sale' AND reference_id = ?",
          [saleId],
        );
        await db.customStatement(
          "DELETE FROM ledger_entries WHERE (reference_type IN ('sale', 'revenue', 'tax_payable', 'sale_return') AND reference_id = ?) OR narration LIKE ?",
          [saleId, '%$invoiceNo%'],
        );
        await db.customStatement(
          'DELETE FROM stock_movements WHERE reason IN (?, ?)',
          ['Sale $invoiceNo', 'Return $invoiceNo'],
        );
        await db.customStatement('DELETE FROM sale_items WHERE sale_id = ?', [saleId]);
        await (db.delete(db.sales)..where((s) => s.id.equals(saleId))).go();
      });
    } catch (e) {
      debugPrint('Local sale cleanup skipped: $e');
    }
  }

  Future<void> deleteSaleRemote(String invoiceNo) async {
    final client = _client;
    if (client == null || invoiceNo.trim().isEmpty) return;
    try {
      await client.from('sales').delete().eq('invoice_no', invoiceNo.trim());
      await client
          .from('incentive_claims')
          .delete()
          .ilike('description', '%${invoiceNo.trim()}%');
      notifyLocalChange('sales');
      notifyLocalChange('all');
    } catch (e) {
      debugPrint('Supabase deleteSaleRemote skipped: $e');
    }
  }

  int _parseIsoToSec(dynamic raw) {
    if (raw == null) return DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (raw is int) return raw > 100000000000 ? raw ~/ 1000 : raw;
    final dt = DateTime.tryParse(raw.toString());
    return (dt ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  }

  int _parseIsoToMs(dynamic raw) {
    if (raw == null) return DateTime.now().millisecondsSinceEpoch;
    if (raw is int) return raw > 100000000000 ? raw : raw * 1000;
    final dt = DateTime.tryParse(raw.toString());
    return (dt ?? DateTime.now()).millisecondsSinceEpoch;
  }

  void startRealtimeSync() {
    if (_client == null || _channels.isNotEmpty) return;
    _activeInstance ??= this;

    const watchedTables = [
      'role_permissions',
      'products',
      'categories',
      'product_batches',
      'stock_movements',
      'purchases',
      'purchase_invoices',
      'employees',
      'customers',
      'suppliers',
      'attendances',
      'leave_requests',
      'sales',
      'employee_requests',
      'incentive_claims',
      'incentive_rules',
      'expenses',
      'leads',
      'quotations',
      'delivery_orders',
      'accounts',
      'projects',
      'plots',
      'plot_bookings',
      'holidays',
      'shifts',
      'payroll_records',
      'held_bills',
    ];

    for (final table in watchedTables) {
      final ch = subscribeToTable(
        table: table,
        onChange: (payload) async {
          final db = database;
          if (table == 'sales' &&
              payload.eventType == PostgresChangeEvent.delete &&
              db != null) {
            final deletedInvNo = payload.oldRecord['invoice_no']?.toString();
            if (deletedInvNo != null && deletedInvNo.isNotEmpty) {
              final existingSale = await (db.select(db.sales)
                    ..where((s) => s.invoiceNo.equals(deletedInvNo)))
                  .getSingleOrNull();
              if (existingSale != null) {
                await _deleteLocalSaleCompletely(db, existingSale.id, deletedInvNo);
                notifyLocalChange('sales');
                notifyLocalChange('all');
              }
            }
          }
          if (table == 'products' &&
              payload.eventType == PostgresChangeEvent.delete &&
              db != null) {
            final deletedSku = payload.oldRecord['sku']?.toString();
            if (deletedSku != null && deletedSku.isNotEmpty) {
              final existing = await (db.select(db.products)
                    ..where((p) => p.sku.equals(deletedSku)))
                  .getSingleOrNull();
              if (existing != null) {
                await _deleteOrDeactivateLocalProduct(db, existing.id);
                notifyLocalChange('products');
              }
            }
          }
          _hydrateDebounce?.cancel();
          _hydrateDebounce = Timer(const Duration(milliseconds: 500), () async {
            await hydrateFromRemote();
            notifyLocalChange(table);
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
      int? remoteEmpId = employeeId;
      if (cashierName != null && cashierName.trim().isNotEmpty) {
        final empMatch = await client
            .from('employees')
            .select('id')
            .eq('workspace_id', 1)
            .ilike('name', cashierName.trim())
            .maybeSingle();
        if (empMatch != null && empMatch['id'] != null) {
          remoteEmpId = (empMatch['id'] as num).toInt();
        }
      }
      final saleRes = await client
          .from('sales')
          .upsert({
            'workspace_id': 1,
            'invoice_no': invoiceNo,
            'employee_id': remoteEmpId,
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

  Future<void> pushHoliday(HolidayModel holiday) async {
    final client = _client;
    if (client == null) return;
    try {
      final existing = await client
          .from('holidays')
          .select('id')
          .eq('workspace_id', holiday.workspaceId)
          .eq('holiday_date', holiday.date)
          .maybeSingle();
      if (existing != null) {
        await client.from('holidays').update({
          'name': holiday.name.trim(),
          'is_optional': holiday.isOptional,
        }).eq('id', existing['id']);
      } else {
        await client.from('holidays').insert({
          'workspace_id': holiday.workspaceId,
          'name': holiday.name.trim(),
          'holiday_date': holiday.date,
          'is_optional': holiday.isOptional,
        });
      }
    } catch (e) {
      debugPrint('Supabase pushHoliday skipped: $e');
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

  Future<void> pushCategory(String name) async {
    final client = _client;
    if (client == null || name.trim().isEmpty) return;
    try {
      await client.from('workspaces').upsert({'id': 1, 'name': 'Darvi Group Agri Tech'});
      final existing = await client
          .from('categories')
          .select('id')
          .eq('workspace_id', 1)
          .eq('name', name.trim())
          .maybeSingle();
      if (existing == null) {
        await client.from('categories').insert({
          'workspace_id': 1,
          'name': name.trim(),
        });
      }
    } catch (e) {
      debugPrint('Supabase pushCategory skipped: $e');
    }
  }

  Future<void> pushProduct({
    required String sku,
    String? oldSku,
    required String name,
    String? barcode,
    String? categoryName,
    required double cost,
    required double price,
    double? mrp,
    String? brand,
    String? notes,
    bool isActive = true,
    required int stockQty,
    required int lowStockThreshold,
    String unit = 'sapling',
    String? hsnCode,
    double gstRate = 0.0,
    String? imagePath,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('workspaces').upsert({'id': 1, 'name': 'Darvi Group Agri Tech'});
      if (oldSku != null && oldSku.trim().isNotEmpty && oldSku.trim() != sku.trim()) {
        await client.from('products').delete().eq('sku', oldSku.trim());
      }
      int? remoteCatId;
      if (categoryName != null && categoryName.trim().isNotEmpty) {
        final catRow = await client
            .from('categories')
            .select('id')
            .eq('workspace_id', 1)
            .eq('name', categoryName.trim())
            .maybeSingle();
        if (catRow != null) {
          remoteCatId = (catRow['id'] as num?)?.toInt();
        } else {
          final insertedCat = await client
              .from('categories')
              .insert({'workspace_id': 1, 'name': categoryName.trim()})
              .select('id')
              .maybeSingle();
          remoteCatId = (insertedCat?['id'] as num?)?.toInt();
        }
      }
      await client.from('products').upsert({
        'workspace_id': 1,
        'category_id': remoteCatId,
        'name': name.trim(),
        'sku': sku.trim(),
        'barcode': barcode,
        'brand': brand,
        'cost': cost,
        'price': price,
        'mrp': mrp ?? price,
        'stock_qty': stockQty,
        'low_stock_threshold': lowStockThreshold,
        'unit': unit,
        'hsn_code': hsnCode,
        'gst_rate': gstRate,
        'image_path': imagePath,
        'is_active': isActive,
        'notes': notes,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'sku');
      notifyLocalChange('products');
    } catch (e) {
      debugPrint('Supabase pushProduct skipped: $e');
    }
  }

  Future<void> archiveProductRemote({
    required String sku,
    required bool isActive,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client
          .from('products')
          .update({
            'is_active': isActive,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('sku', sku.trim());
      notifyLocalChange('products');
    } catch (e) {
      debugPrint('Supabase archiveProductRemote skipped: $e');
    }
  }

  Future<void> deleteProductRemote(String sku) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('products').delete().eq('sku', sku.trim());
      notifyLocalChange('products');
    } catch (e) {
      debugPrint('Supabase deleteProductRemote skipped: $e');
    }
  }

  Future<void> updateCategoryRemote({
    required String oldName,
    required String newName,
  }) async {
    final client = _client;
    if (client == null || newName.trim().isEmpty) return;
    try {
      await client
          .from('categories')
          .update({'name': newName.trim()})
          .eq('workspace_id', 1)
          .eq('name', oldName.trim());
      notifyLocalChange('categories');
    } catch (e) {
      debugPrint('Supabase updateCategoryRemote skipped: $e');
    }
  }

  Future<void> deleteCategoryRemote(String name) async {
    final client = _client;
    if (client == null || name.trim().isEmpty) return;
    try {
      await client
          .from('categories')
          .delete()
          .eq('workspace_id', 1)
          .eq('name', name.trim());
      notifyLocalChange('categories');
    } catch (e) {
      debugPrint('Supabase deleteCategoryRemote skipped: $e');
    }
  }

  /// Upload a local product image file to Supabase Storage (`product-images` bucket)
  /// and return the public HTTPS URL. Returns null if offline or upload fails.
  Future<String?> uploadProductImage({
    required String filePath,
    required String sku,
  }) async {
    final client = _client;
    if (client == null) return null;
    try {
      final file = File(filePath);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      final lower = filePath.toLowerCase();
      final ext = lower.endsWith('.png')
          ? 'png'
          : (lower.endsWith('.webp') ? 'webp' : 'jpg');
      final contentType = ext == 'png'
          ? 'image/png'
          : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
      final safeSku = sku.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final storagePath = 'products/${safeSku}_${DateTime.now().millisecondsSinceEpoch}.$ext';

      await client.storage.from('product-images').uploadBinary(
            storagePath,
            bytes,
            fileOptions: FileOptions(contentType: contentType, upsert: true),
          );
      return client.storage.from('product-images').getPublicUrl(storagePath);
    } catch (e) {
      debugPrint('Supabase uploadProductImage skipped: $e');
      return null;
    }
  }

  Future<void> pushStockMovement({
    required String productSku,
    required String type,
    required int qtyChange,
    String? reason,
    double? unitCost,
    String? batchNumber,
    int? balanceAfter,
    int? supplierId,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      final prodRow = await client
          .from('products')
          .select('id')
          .eq('sku', productSku.trim())
          .maybeSingle();
      final remoteProdId = (prodRow?['id'] as num?)?.toInt();
      if (remoteProdId == null) return;
      await client.from('stock_movements').insert({
        'workspace_id': 1,
        'product_id': remoteProdId,
        'type': type,
        'qty_change': qtyChange,
        if (reason != null) 'reason': reason,
        if (unitCost != null) 'unit_cost': unitCost,
        if (batchNumber != null) 'batch_number': batchNumber,
        if (balanceAfter != null) 'balance_after': balanceAfter,
        if (supplierId != null) 'supplier_id': supplierId,
      });
    } catch (e) {
      debugPrint('Supabase pushStockMovement skipped: $e');
    }
  }

  Future<void> pushProductBatch({
    required String productSku,
    required String batchNumber,
    DateTime? mfgDate,
    DateTime? expiryDate,
    required double costPrice,
    required double sellingPrice,
    required int quantity,
    required int initialQuantity,
    String status = 'active',
    int? supplierId,
    String? notes,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      final prodRow = await client
          .from('products')
          .select('id')
          .eq('sku', productSku.trim())
          .maybeSingle();
      final remoteProdId = (prodRow?['id'] as num?)?.toInt();
      if (remoteProdId == null) return;
      await client.from('product_batches').insert({
        'workspace_id': 1,
        'product_id': remoteProdId,
        'batch_number': batchNumber.trim(),
        if (mfgDate != null) 'mfg_date': mfgDate.toUtc().toIso8601String(),
        if (expiryDate != null) 'expiry_date': expiryDate.toUtc().toIso8601String(),
        'cost_price': costPrice,
        'selling_price': sellingPrice,
        'quantity': quantity,
        'initial_quantity': initialQuantity,
        'status': status,
        if (supplierId != null) 'supplier_id': supplierId,
        if (notes != null) 'notes': notes,
      });
    } catch (e) {
      debugPrint('Supabase pushProductBatch skipped: $e');
    }
  }

  /// Sync updated `stock_qty` and `cost` for a list of local product IDs to Supabase.
  Future<void> syncProductStocksByLocalIds(
    AppDatabase db,
    Iterable<int> localProductIds,
  ) async {
    final client = _client;
    if (client == null) return;
    final ids = localProductIds.toSet().toList();
    if (ids.isEmpty) return;
    try {
      final rows = await (db.select(db.products)..where((p) => p.id.isIn(ids))).get();
      for (final p in rows) {
        await client
            .from('products')
            .update({
              'stock_qty': p.stockQty,
              'cost': p.cost,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            })
            .eq('sku', p.sku);
      }
      notifyLocalChange('products');
    } catch (e) {
      debugPrint('Supabase syncProductStocksByLocalIds skipped: $e');
    }
  }

  Future<void> pushSupplier({
    required String name,
    String? phone,
    String? email,
    String? gstin,
    String? address,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('workspaces').upsert({'id': 1, 'name': 'Darvi Group Agri Tech'});
      final existing = await client
          .from('suppliers')
          .select('id')
          .eq('workspace_id', 1)
          .eq('name', name.trim())
          .maybeSingle();
      if (existing != null) {
        await client.from('suppliers').update({
          if (phone != null) 'phone': phone.trim(),
          if (email != null) 'email': email.trim(),
          if (gstin != null) 'gstin': gstin.trim(),
          if (address != null) 'address': address.trim(),
        }).eq('id', existing['id']);
      } else {
        await client.from('suppliers').insert({
          'workspace_id': 1,
          'name': name.trim(),
          if (phone != null) 'phone': phone.trim(),
          if (email != null) 'email': email.trim(),
          if (gstin != null) 'gstin': gstin.trim(),
          if (address != null) 'address': address.trim(),
        });
      }
    } catch (e) {
      debugPrint('Supabase pushSupplier skipped: $e');
    }
  }

  Future<void> pushEmployeeRequest({
    required String referenceNo,
    required String requestType,
    required String employeeName,
    required String customerName,
    required String payloadJson,
    required double totalAmount,
    required String status,
    String? adminNote,
    DateTime? reviewedAt,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      final existing = await client
          .from('employee_requests')
          .select('id')
          .eq('workspace_id', 1)
          .eq('title', referenceNo)
          .maybeSingle();
      final data = {
        'workspace_id': 1,
        'request_type': requestType,
        'title': referenceNo,
        'employee_name': employeeName,
        'description': customerName,
        'payload_json': payloadJson,
        'amount': totalAmount,
        'status': status,
        if (adminNote != null) 'review_note': adminNote,
        if (reviewedAt != null) 'reviewed_at': reviewedAt.toUtc().toIso8601String(),
      };
      if (existing != null) {
        await client.from('employee_requests').update(data).eq('id', existing['id']);
      } else {
        await client.from('employee_requests').insert(data);
      }
    } catch (e) {
      debugPrint('Supabase pushEmployeeRequest skipped: $e');
    }
  }

  Future<void> pushLeaveRequest({
    required int employeeId,
    required String leaveType,
    required DateTime startDate,
    required DateTime endDate,
    required String reason,
    required String status,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('leave_requests').insert({
        'workspace_id': 1,
        'employee_id': employeeId,
        'leave_type': leaveType,
        'start_date': startDate.toIso8601String().split('T').first,
        'end_date': endDate.toIso8601String().split('T').first,
        'reason': reason,
        'status': status,
      });
    } catch (e) {
      debugPrint('Supabase pushLeaveRequest skipped: $e');
    }
  }

  Future<void> pushExpense({
    required String category,
    required double amount,
    int? accountId,
    required String paymentMethod,
    String? description,
    required DateTime expenseDate,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('expenses').insert({
        'workspace_id': 1,
        'category': category,
        'amount': amount,
        if (accountId != null) 'account_id': accountId,
        'payment_method': paymentMethod,
        if (description != null) 'description': description,
        'expense_date': expenseDate.toIso8601String().split('T').first,
      });
    } catch (e) {
      debugPrint('Supabase pushExpense skipped: $e');
    }
  }

  Future<void> pushLead({
    required String name,
    required String phone,
    String? email,
    String source = 'Walk-in',
    String stage = 'new',
    String? requirements,
    double budget = 0.0,
    DateTime? nextFollowUpDate,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      final existing = await client
          .from('leads')
          .select('id')
          .eq('workspace_id', 1)
          .eq('phone', phone.trim())
          .maybeSingle();
      final data = {
        'workspace_id': 1,
        'name': name.trim(),
        'phone': phone.trim(),
        if (email != null) 'email': email.trim(),
        'source': source,
        'status': stage,
        if (requirements != null) 'requirements': requirements,
        'budget': budget,
        if (nextFollowUpDate != null) 'next_follow_up': nextFollowUpDate.toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
      if (existing != null) {
        await client.from('leads').update(data).eq('id', existing['id']);
      } else {
        await client.from('leads').insert(data);
      }
    } catch (e) {
      debugPrint('Supabase pushLead skipped: $e');
    }
  }

  Future<void> deleteLeadRemote(String phone) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('leads').delete().eq('workspace_id', 1).eq('phone', phone.trim());
    } catch (e) {
      debugPrint('Supabase deleteLeadRemote skipped: $e');
    }
  }
}
