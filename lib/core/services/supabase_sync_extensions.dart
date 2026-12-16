part of 'supabase_sync_service.dart';

extension SupabaseSyncExtended on SupabaseSyncService {
  int _parseEpochSeconds(dynamic raw) {
    if (raw == null) return DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (raw is int) return raw > 100000000000 ? raw ~/ 1000 : raw;
    if (raw is num) {
      final v = raw.toInt();
      return v > 100000000000 ? v ~/ 1000 : v;
    }
    final dt = DateTime.tryParse(raw.toString());
    return (dt ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  }

  Future<void> _hydrateExtendedFromRemote(
    SupabaseClient client,
    AppDatabase db, {
    required Map<int, int> remoteEmpIdToLocalId,
    required Map<int, int> remoteProdIdToLocalId,
    required Map<int, int> remoteCustIdToLocalId,
  }) async {
    // A. Accounts
    final remoteAccIdToLocalId = <int, int>{};
    try {
      final accRows = await client.from('accounts').select().eq('workspace_id', 1);
      for (final row in accRows) {
        final name = row['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final existing = await db.customSelect(
          'SELECT id FROM accounts WHERE workspace_id = 1 AND name = ? LIMIT 1',
          variables: [Variable.withString(name)],
          readsFrom: {},
        ).getSingleOrNull();
        final type = row['type']?.toString() ?? 'cash';
        final accNum = row['account_number']?.toString();
        final upiId = row['upi_id']?.toString();
        final balance = (row['balance'] as num?)?.toDouble() ?? 0.0;
        final isDef = row['is_default'] == true ? 1 : 0;
        final isAct = row['is_active'] != false ? 1 : 0;
        if (existing != null) {
          final localId = (existing.data['id'] as num).toInt();
          await db.customStatement(
            'UPDATE accounts SET type = ?, account_number = ?, upi_id = ?, balance = ?, is_default = ?, is_active = ? WHERE id = ?',
            [type, accNum, upiId, balance, isDef, isAct, localId],
          );
          if (row['id'] != null) remoteAccIdToLocalId[(row['id'] as num).toInt()] = localId;
        } else {
          final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          await db.customStatement(
            'INSERT INTO accounts (workspace_id, name, type, account_number, upi_id, balance, is_default, is_active, created_at) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?)',
            [name, type, accNum, upiId, balance, isDef, isAct, nowSec],
          );
          final inserted = await db.customSelect('SELECT last_insert_rowid() AS id', readsFrom: {}).getSingle();
          if (row['id'] != null) remoteAccIdToLocalId[(row['id'] as num).toInt()] = (inserted.data['id'] as num).toInt();
        }
      }
    } catch (e) {
      debugPrint('Supabase accounts sync skipped: $e');
    }

    // B. Shifts
    try {
      final shiftRows = await client.from('shifts').select().eq('workspace_id', 1);
      for (final row in shiftRows) {
        final name = row['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        final existing = await db.customSelect(
          'SELECT id FROM shifts WHERE workspace_id = 1 AND name = ? LIMIT 1',
          variables: [Variable.withString(name)],
          readsFrom: {},
        ).getSingleOrNull();
        final start = row['start_time']?.toString() ?? '09:00';
        final end = row['end_time']?.toString() ?? '18:00';
        final brk = (row['break_minutes'] as num?)?.toInt() ?? 60;
        final grace = (row['grace_minutes'] as num?)?.toInt() ?? 15;
        final over = row['is_overnight'] == true ? 1 : 0;
        final active = row['is_active'] != false ? 1 : 0;
        if (existing != null) {
          await db.customStatement(
            'UPDATE shifts SET start_time = ?, end_time = ?, break_minutes = ?, grace_minutes = ?, is_overnight = ?, is_active = ? WHERE id = ?',
            [start, end, brk, grace, over, active, existing.data['id']],
          );
        } else {
          final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          await db.customStatement(
            'INSERT INTO shifts (workspace_id, name, start_time, end_time, break_minutes, grace_minutes, is_overnight, is_active, created_at) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?)',
            [name, start, end, brk, grace, over, active, nowSec],
          );
        }
      }
    } catch (e) {
      debugPrint('Supabase shifts sync skipped: $e');
    }

    // C. Projects & Plots
    final remoteProjIdToLocalId = <int, int>{};
    final remotePlotIdToLocalId = <int, int>{};
    try {
      final projRows = await client.from('projects').select().eq('workspace_id', 1);
      for (final row in projRows) {
        final code = row['code']?.toString() ?? '';
        final name = row['name']?.toString() ?? '';
        if (code.isEmpty || name.isEmpty) continue;
        final existing = await db.customSelect(
          'SELECT id FROM projects WHERE workspace_id = 1 AND code = ? LIMIT 1',
          variables: [Variable.withString(code)],
          readsFrom: {},
        ).getSingleOrNull();
        final loc = row['location']?.toString();
        final area = (row['total_area'] as num?)?.toDouble() ?? 0.0;
        final totalPlots = (row['total_plots'] as num?)?.toInt() ?? 0;
        final desc = row['description']?.toString();
        final status = row['status']?.toString() ?? 'active';
        if (existing != null) {
          final localId = (existing.data['id'] as num).toInt();
          await db.customStatement(
            'UPDATE projects SET name = ?, location = ?, total_area = ?, total_plots = ?, description = ?, status = ? WHERE id = ?',
            [name, loc, area, totalPlots, desc, status, localId],
          );
          if (row['id'] != null) remoteProjIdToLocalId[(row['id'] as num).toInt()] = localId;
        } else {
          final createdAt = _parseEpochSeconds(row['created_at']);
          await db.customStatement(
            'INSERT INTO projects (workspace_id, name, code, location, total_area, total_plots, description, status, created_at) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?)',
            [name, code, loc, area, totalPlots, desc, status, createdAt],
          );
          final inserted = await db.customSelect('SELECT last_insert_rowid() AS id', readsFrom: {}).getSingle();
          if (row['id'] != null) remoteProjIdToLocalId[(row['id'] as num).toInt()] = (inserted.data['id'] as num).toInt();
        }
      }

      final plotRows = await client.from('plots').select().eq('workspace_id', 1);
      for (final row in plotRows) {
        final uniqueId = row['unique_plot_id']?.toString() ?? '';
        final plotNo = row['plot_number']?.toString() ?? '';
        final localProjId = remoteProjIdToLocalId[(row['project_id'] as num?)?.toInt() ?? -1];
        if (uniqueId.isEmpty || plotNo.isEmpty || localProjId == null) continue;
        final existing = await db.customSelect(
          'SELECT id FROM plots WHERE unique_plot_id = ? LIMIT 1',
          variables: [Variable.withString(uniqueId)],
          readsFrom: {},
        ).getSingleOrNull();
        final dims = row['dimensions']?.toString();
        final areaSqFt = (row['area_sq_ft'] as num?)?.toDouble() ?? 0.0;
        final surveyNo = row['survey_number']?.toString();
        final status = row['status']?.toString() ?? 'available';
        final basePrice = (row['base_price'] as num?)?.toDouble() ?? 0.0;
        final totalPrice = (row['total_price'] as num?)?.toDouble() ?? 0.0;
        final crop = row['crop_type']?.toString();
        final plantation = row['plantation_details']?.toString();
        final notes = row['notes']?.toString();
        if (existing != null) {
          final localId = (existing.data['id'] as num).toInt();
          await db.customStatement(
            'UPDATE plots SET project_id = ?, plot_number = ?, dimensions = ?, area_sq_ft = ?, survey_number = ?, status = ?, base_price = ?, total_price = ?, crop_type = ?, plantation_details = ?, notes = ? WHERE id = ?',
            [localProjId, plotNo, dims, areaSqFt, surveyNo, status, basePrice, totalPrice, crop, plantation, notes, localId],
          );
          if (row['id'] != null) remotePlotIdToLocalId[(row['id'] as num).toInt()] = localId;
        } else {
          final nowSec = _parseEpochSeconds(row['created_at']);
          await db.customStatement(
            'INSERT INTO plots (workspace_id, project_id, plot_number, unique_plot_id, dimensions, area_sq_ft, survey_number, status, base_price, total_price, crop_type, plantation_details, notes, created_at, updated_at) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [localProjId, plotNo, uniqueId, dims, areaSqFt, surveyNo, status, basePrice, totalPrice, crop, plantation, notes, nowSec, nowSec],
          );
          final inserted = await db.customSelect('SELECT last_insert_rowid() AS id', readsFrom: {}).getSingle();
          if (row['id'] != null) remotePlotIdToLocalId[(row['id'] as num).toInt()] = (inserted.data['id'] as num).toInt();
        }
      }
    } catch (e) {
      debugPrint('Supabase projects/plots sync skipped: $e');
    }

    // D. Plot Bookings & Installments
    try {
      final bookingRows = await client.from('plot_bookings').select().eq('workspace_id', 1);
      for (final row in bookingRows) {
        final bookingNo = row['booking_no']?.toString() ?? '';
        if (bookingNo.isEmpty) continue;
        final localPlotId = remotePlotIdToLocalId[(row['plot_id'] as num?)?.toInt() ?? -1];
        if (localPlotId == null) continue;
        final localCustId = remoteCustIdToLocalId[(row['customer_id'] as num?)?.toInt() ?? -1] ?? 1;
        final localEmpId = remoteEmpIdToLocalId[(row['employee_id'] as num?)?.toInt() ?? -1];
        final totalAmt = (row['total_amount'] as num?)?.toDouble() ?? 0.0;
        final tokenAmt = (row['token_amount'] as num?)?.toDouble() ?? 0.0;
        final paidAmt = (row['paid_amount'] as num?)?.toDouble() ?? 0.0;
        final status = row['status']?.toString() ?? 'active';
        final bookingDate = _parseEpochSeconds(row['booking_date']);
        final notes = row['notes']?.toString();
        final existing = await db.customSelect(
          'SELECT id FROM plot_bookings WHERE booking_no = ? LIMIT 1',
          variables: [Variable.withString(bookingNo)],
          readsFrom: {},
        ).getSingleOrNull();
        int localBookingId;
        if (existing != null) {
          localBookingId = (existing.data['id'] as num).toInt();
          await db.customStatement(
            'UPDATE plot_bookings SET total_amount = ?, token_amount = ?, paid_amount = ?, status = ?, notes = ? WHERE id = ?',
            [totalAmt, tokenAmt, paidAmt, status, notes, localBookingId],
          );
        } else {
          await db.customStatement(
            'INSERT INTO plot_bookings (workspace_id, booking_no, plot_id, customer_id, employee_id, total_amount, token_amount, paid_amount, status, booking_date, notes, created_at) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [bookingNo, localPlotId, localCustId, localEmpId, totalAmt, tokenAmt, paidAmt, status, bookingDate, notes, bookingDate],
          );
          final inserted = await db.customSelect('SELECT last_insert_rowid() AS id', readsFrom: {}).getSingle();
          localBookingId = (inserted.data['id'] as num).toInt();
        }

        if (row['id'] != null) {
          final instRows = await client.from('booking_installments').select().eq('booking_id', row['id']);
          for (final ir in instRows) {
            final instNo = (ir['installment_no'] as num?)?.toInt() ?? 1;
            final dueDate = _parseEpochSeconds(ir['due_date']);
            final amount = (ir['amount'] as num?)?.toDouble() ?? 0.0;
            final paid = (ir['paid_amount'] as num?)?.toDouble() ?? 0.0;
            final iStatus = ir['status']?.toString() ?? 'pending';
            final paidAt = ir['paid_at'] != null ? _parseEpochSeconds(ir['paid_at']) : null;
            final exInst = await db.customSelect(
              'SELECT id FROM booking_installments WHERE booking_id = ? AND installment_no = ? LIMIT 1',
              variables: [Variable.withInt(localBookingId), Variable.withInt(instNo)],
              readsFrom: {},
            ).getSingleOrNull();
            if (exInst != null) {
              await db.customStatement(
                'UPDATE booking_installments SET paid_amount = ?, status = ?, paid_at = ? WHERE id = ?',
                [paid, iStatus, paidAt, exInst.data['id']],
              );
            } else {
              await db.customStatement(
                'INSERT INTO booking_installments (booking_id, installment_no, due_date, amount, paid_amount, status, paid_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
                [localBookingId, instNo, dueDate, amount, paid, iStatus, paidAt],
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Supabase bookings sync skipped: $e');
    }

    // E. Quotations & Items
    try {
      final qRows = await client.from('quotations').select().eq('workspace_id', 1).order('created_at', ascending: false).limit(100);
      for (final row in qRows) {
        final qNo = row['quotation_no']?.toString() ?? '';
        if (qNo.isEmpty) continue;
        final localCustId = row['customer_id'] != null ? remoteCustIdToLocalId[(row['customer_id'] as num).toInt()] : null;
        final localPlotId = row['plot_id'] != null ? remotePlotIdToLocalId[(row['plot_id'] as num).toInt()] : null;
        final localEmpId = row['employee_id'] != null ? remoteEmpIdToLocalId[(row['employee_id'] as num).toInt()] : null;
        final subtotal = (row['subtotal'] as num?)?.toDouble() ?? 0.0;
        final discount = (row['discount_total'] as num?)?.toDouble() ?? 0.0;
        final tax = (row['tax_total'] as num?)?.toDouble() ?? 0.0;
        final total = (row['total'] as num?)?.toDouble() ?? 0.0;
        final status = row['status']?.toString() ?? 'draft';
        final validUntil = row['valid_until'] != null ? _parseEpochSeconds(row['valid_until']) : null;
        final notes = row['notes']?.toString();
        final createdAt = _parseEpochSeconds(row['created_at']);
        final existing = await db.customSelect(
          'SELECT id FROM quotations WHERE quotation_no = ? LIMIT 1',
          variables: [Variable.withString(qNo)],
          readsFrom: {},
        ).getSingleOrNull();
        int localQId;
        if (existing != null) {
          localQId = (existing.data['id'] as num).toInt();
          await db.customStatement(
            'UPDATE quotations SET status = ?, subtotal = ?, discount_total = ?, tax_total = ?, total = ?, notes = ? WHERE id = ?',
            [status, subtotal, discount, tax, total, notes, localQId],
          );
        } else {
          await db.customStatement(
            'INSERT INTO quotations (workspace_id, quotation_no, customer_id, plot_id, employee_id, subtotal, discount_total, tax_total, total, status, valid_until, notes, created_at) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [qNo, localCustId, localPlotId, localEmpId, subtotal, discount, tax, total, status, validUntil, notes, createdAt],
          );
          final inserted = await db.customSelect('SELECT last_insert_rowid() AS id', readsFrom: {}).getSingle();
          localQId = (inserted.data['id'] as num).toInt();
        }
        if (row['id'] != null) {
          final existingItems = await db.customSelect(
            'SELECT COUNT(*) AS c FROM quotation_items WHERE quotation_id = ?',
            variables: [Variable.withInt(localQId)],
            readsFrom: {},
          ).getSingle();
          if (((existingItems.data['c'] as num?)?.toInt() ?? 0) == 0) {
            final itemRows = await client.from('quotation_items').select().eq('quotation_id', row['id']);
            for (final it in itemRows) {
              final localProdId = it['product_id'] != null ? remoteProdIdToLocalId[(it['product_id'] as num).toInt()] : null;
              await db.customStatement(
                'INSERT INTO quotation_items (quotation_id, product_id, description, qty, unit_price, discount, tax_rate, line_total) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
                [
                  localQId,
                  localProdId,
                  it['description']?.toString() ?? '',
                  (it['qty'] as num?)?.toInt() ?? 1,
                  (it['unit_price'] as num?)?.toDouble() ?? 0.0,
                  (it['discount'] as num?)?.toDouble() ?? 0.0,
                  (it['tax_rate'] as num?)?.toDouble() ?? 0.0,
                  (it['line_total'] as num?)?.toDouble() ?? 0.0,
                ],
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Supabase quotations sync skipped: $e');
    }

    // F. Delivery Orders & Items
    try {
      final dRows = await client.from('delivery_orders').select().eq('workspace_id', 1).order('created_at', ascending: false).limit(100);
      for (final row in dRows) {
        final dNo = row['delivery_no']?.toString() ?? '';
        if (dNo.isEmpty) continue;
        final localCustId = row['customer_id'] != null ? remoteCustIdToLocalId[(row['customer_id'] as num).toInt()] : null;
        final localEmpId = row['employee_id'] != null ? remoteEmpIdToLocalId[(row['employee_id'] as num).toInt()] : null;
        final addr = row['delivery_address']?.toString() ?? '';
        final driverName = row['driver_name']?.toString();
        final driverPhone = row['driver_phone']?.toString();
        final vehicleNo = row['vehicle_no']?.toString();
        final status = row['status']?.toString() ?? 'pending';
        final scheduled = row['scheduled_date'] != null ? _parseEpochSeconds(row['scheduled_date']) : null;
        final delivered = row['delivered_at'] != null ? _parseEpochSeconds(row['delivered_at']) : null;
        final notes = row['notes']?.toString();
        final createdAt = _parseEpochSeconds(row['created_at']);
        final existing = await db.customSelect(
          'SELECT id FROM delivery_orders WHERE delivery_no = ? LIMIT 1',
          variables: [Variable.withString(dNo)],
          readsFrom: {},
        ).getSingleOrNull();
        int localDId;
        if (existing != null) {
          localDId = (existing.data['id'] as num).toInt();
          await db.customStatement(
            'UPDATE delivery_orders SET status = ?, delivered_at = ?, driver_name = ?, driver_phone = ?, vehicle_no = ?, notes = ? WHERE id = ?',
            [status, delivered, driverName, driverPhone, vehicleNo, notes, localDId],
          );
        } else {
          await db.customStatement(
            'INSERT INTO delivery_orders (workspace_id, delivery_no, customer_id, employee_id, delivery_address, driver_name, driver_phone, vehicle_no, status, scheduled_date, delivered_at, notes, created_at) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [dNo, localCustId, localEmpId, addr, driverName, driverPhone, vehicleNo, status, scheduled, delivered, notes, createdAt],
          );
          final inserted = await db.customSelect('SELECT last_insert_rowid() AS id', readsFrom: {}).getSingle();
          localDId = (inserted.data['id'] as num).toInt();
        }
        if (row['id'] != null) {
          final existingItems = await db.customSelect(
            'SELECT COUNT(*) AS c FROM delivery_order_items WHERE delivery_order_id = ?',
            variables: [Variable.withInt(localDId)],
            readsFrom: {},
          ).getSingle();
          if (((existingItems.data['c'] as num?)?.toInt() ?? 0) == 0) {
            final itemRows = await client.from('delivery_order_items').select().eq('delivery_order_id', row['id']);
            for (final it in itemRows) {
              final localProdId = it['product_id'] != null ? remoteProdIdToLocalId[(it['product_id'] as num).toInt()] : null;
              await db.customStatement(
                'INSERT INTO delivery_order_items (delivery_order_id, product_id, product_name, qty) VALUES (?, ?, ?, ?)',
                [localDId, localProdId ?? 0, it['product_name']?.toString() ?? '', (it['qty'] as num?)?.toInt() ?? 1],
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Supabase delivery_orders sync skipped: $e');
    }

    // G. Payroll Records & Sales Targets
    try {
      final prRows = await client.from('payroll_records').select().eq('workspace_id', 1);
      for (final row in prRows) {
        final localEmpId = remoteEmpIdToLocalId[(row['employee_id'] as num?)?.toInt() ?? -1];
        if (localEmpId == null) continue;
        final month = (row['month'] as num?)?.toInt() ?? 1;
        final year = (row['year'] as num?)?.toInt() ?? 2026;
        final basic = (row['basic_salary'] as num?)?.toDouble() ?? 0.0;
        final inc = (row['incentive_amount'] as num?)?.toDouble() ?? 0.0;
        final allow = (row['allowances'] as num?)?.toDouble() ?? 0.0;
        final ded = (row['deductions'] as num?)?.toDouble() ?? 0.0;
        final net = (row['net_salary'] as num?)?.toDouble() ?? 0.0;
        final status = row['status']?.toString() ?? 'pending';
        final paidDate = row['paid_date'] != null ? _parseEpochSeconds(row['paid_date']) : null;
        final notes = row['notes']?.toString();
        final existing = await db.customSelect(
          'SELECT id FROM payroll_records WHERE workspace_id = 1 AND employee_id = ? AND month = ? AND year = ? LIMIT 1',
          variables: [Variable.withInt(localEmpId), Variable.withInt(month), Variable.withInt(year)],
          readsFrom: {},
        ).getSingleOrNull();
        if (existing != null) {
          await db.customStatement(
            'UPDATE payroll_records SET basic_salary = ?, incentive_amount = ?, allowances = ?, deductions = ?, net_salary = ?, status = ?, paid_date = ?, notes = ? WHERE id = ?',
            [basic, inc, allow, ded, net, status, paidDate, notes, existing.data['id']],
          );
        } else {
          final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          await db.customStatement(
            'INSERT INTO payroll_records (workspace_id, employee_id, month, year, basic_salary, incentive_amount, allowances, deductions, net_salary, status, paid_date, notes, created_at) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [localEmpId, month, year, basic, inc, allow, ded, net, status, paidDate, notes, nowSec],
          );
        }
      }
    } catch (e) {
      debugPrint('Supabase payroll_records sync skipped: $e');
    }

    // H. Held Bills
    try {
      final hbRows = await client.from('held_bills').select().eq('workspace_id', 1);
      for (final row in hbRows) {
        final holdNo = row['hold_no']?.toString() ?? '';
        if (holdNo.isEmpty) continue;
        final existing = await db.customSelect(
          'SELECT id FROM held_bills WHERE hold_no = ? LIMIT 1',
          variables: [Variable.withString(holdNo)],
          readsFrom: {},
        ).getSingleOrNull();
        if (existing == null) {
          final localCustId = row['customer_id'] != null ? remoteCustIdToLocalId[(row['customer_id'] as num).toInt()] : null;
          final localEmpId = row['employee_id'] != null ? remoteEmpIdToLocalId[(row['employee_id'] as num).toInt()] : null;
          await db.customStatement(
            'INSERT INTO held_bills (workspace_id, hold_no, customer_id, employee_id, cart_json, subtotal, notes, created_at) VALUES (1, ?, ?, ?, ?, ?, ?, ?)',
            [
              holdNo,
              localCustId,
              localEmpId,
              row['cart_json']?.toString() ?? '[]',
              (row['subtotal'] as num?)?.toDouble() ?? 0.0,
              row['notes']?.toString(),
              _parseEpochSeconds(row['created_at']),
            ],
          );
        }
      }
    } catch (e) {
      debugPrint('Supabase held_bills sync skipped: $e');
    }

    // I. Purchase Invoices
    try {
      final piRows = await client.from('purchase_invoices').select().eq('workspace_id', 1).order('created_at', ascending: false).limit(100);
      for (final row in piRows) {
        final invNo = row['invoice_no']?.toString() ?? '';
        if (invNo.isEmpty) continue;
        final existing = await db.customSelect(
          'SELECT id FROM purchase_invoices WHERE invoice_no = ? LIMIT 1',
          variables: [Variable.withString(invNo)],
          readsFrom: {},
        ).getSingleOrNull();
        if (existing != null) {
          await db.customStatement(
            'UPDATE purchase_invoices SET paid = ?, status = ?, notes = ? WHERE id = ?',
            [(row['paid'] as num?)?.toDouble() ?? 0.0, row['status']?.toString() ?? 'pending', row['notes']?.toString(), existing.data['id']],
          );
        }
      }
    } catch (e) {
      debugPrint('Supabase purchase_invoices sync skipped: $e');
    }
  }

  Future<void> pushAccount({
    required String name,
    required String type,
    String? accountNumber,
    String? upiId,
    required double balance,
    bool isDefault = false,
    bool isActive = true,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      final existing = await client
          .from('accounts')
          .select('id')
          .eq('workspace_id', 1)
          .eq('name', name.trim())
          .maybeSingle();
      final data = {
        'workspace_id': 1,
        'name': name.trim(),
        'type': type,
        'account_number': accountNumber,
        'upi_id': upiId,
        'balance': balance,
        'is_default': isDefault,
        'is_active': isActive,
      };
      if (existing != null) {
        await client.from('accounts').update(data).eq('id', existing['id']);
      } else {
        await client.from('accounts').insert(data);
      }
    } catch (e) {
      debugPrint('Supabase pushAccount skipped: $e');
    }
  }

  Future<void> pushProject({
    required String name,
    required String code,
    String? location,
    double totalArea = 0.0,
    int totalPlots = 0,
    String? description,
    String status = 'active',
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('projects').upsert({
        'workspace_id': 1,
        'name': name.trim(),
        'code': code.trim(),
        'location': location,
        'total_area': totalArea,
        'total_plots': totalPlots,
        'description': description,
        'status': status,
      }, onConflict: 'code');
    } catch (e) {
      debugPrint('Supabase pushProject skipped: $e');
    }
  }

  Future<void> pushPlot({
    required String projectCode,
    required String plotNumber,
    required String uniquePlotId,
    String? dimensions,
    double areaSqFt = 0.0,
    String? surveyNumber,
    required String status,
    required double basePrice,
    required double totalPrice,
    String? cropType,
    String? plantationDetails,
    String? notes,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      final proj = await client.from('projects').select('id').eq('code', projectCode.trim()).maybeSingle();
      if (proj == null) return;
      await client.from('plots').upsert({
        'workspace_id': 1,
        'project_id': proj['id'],
        'plot_number': plotNumber.trim(),
        'unique_plot_id': uniquePlotId.trim(),
        'dimensions': dimensions,
        'area_sq_ft': areaSqFt,
        'survey_number': surveyNumber,
        'status': status,
        'base_price': basePrice,
        'total_price': totalPrice,
        'crop_type': cropType,
        'plantation_details': plantationDetails,
        'notes': notes,
        'updated_at': DateTime.now().toIso8601String(),
      }, onConflict: 'unique_plot_id');
    } catch (e) {
      debugPrint('Supabase pushPlot skipped: $e');
    }
  }

  Future<void> deletePlotRemote(String uniquePlotId) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('plots').delete().eq('unique_plot_id', uniquePlotId.trim());
    } catch (e) {
      debugPrint('Supabase deletePlotRemote skipped: $e');
    }
  }

  Future<void> pushPlotBooking({
    required String bookingNo,
    String? uniquePlotId,
    String? customerPhone,
    String? customerName,
    String? employeeCode,
    required double totalAmount,
    required double tokenAmount,
    required double paidAmount,
    required String status,
    required DateTime bookingDate,
    String? notes,
    List<Map<String, dynamic>> installments = const [],
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      int? plotId;
      if (uniquePlotId != null && uniquePlotId.isNotEmpty) {
        final p = await client.from('plots').select('id').eq('unique_plot_id', uniquePlotId).maybeSingle();
        plotId = (p?['id'] as num?)?.toInt();
      }
      int? customerId;
      if (customerPhone != null && customerPhone.isNotEmpty) {
        final c = await client.from('customers').select('id').eq('workspace_id', 1).eq('phone', customerPhone).maybeSingle();
        customerId = (c?['id'] as num?)?.toInt();
      }
      if (customerId == null && customerName != null && customerName.isNotEmpty) {
        final c = await client.from('customers').select('id').eq('workspace_id', 1).eq('name', customerName).maybeSingle();
        customerId = (c?['id'] as num?)?.toInt();
      }
      int? employeeId;
      if (employeeCode != null && employeeCode.isNotEmpty) {
        final e = await client.from('employees').select('id').eq('employee_code', employeeCode).maybeSingle();
        employeeId = (e?['id'] as num?)?.toInt();
      }

      final row = await client.from('plot_bookings').upsert({
        'workspace_id': 1,
        'booking_no': bookingNo.trim(),
        if (plotId != null) 'plot_id': plotId,
        if (customerId != null) 'customer_id': customerId,
        if (employeeId != null) 'employee_id': employeeId,
        'total_amount': totalAmount,
        'token_amount': tokenAmount,
        'paid_amount': paidAmount,
        'status': status,
        'booking_date': bookingDate.toIso8601String(),
        'notes': notes,
      }, onConflict: 'booking_no').select('id').single();

      final remoteBookingId = (row['id'] as num).toInt();
      if (installments.isNotEmpty) {
        await client.from('booking_installments').delete().eq('booking_id', remoteBookingId);
        await client.from('booking_installments').insert(
          installments.map((i) => {...i, 'booking_id': remoteBookingId}).toList(),
        );
      }
    } catch (e) {
      debugPrint('Supabase pushPlotBooking skipped: $e');
    }
  }

  Future<void> pushQuotation({
    required String quotationNo,
    String? customerPhone,
    String? customerName,
    String? uniquePlotId,
    String? employeeCode,
    required double subtotal,
    required double discountTotal,
    required double taxTotal,
    required double total,
    required String status,
    DateTime? validUntil,
    String? notes,
    List<Map<String, dynamic>> items = const [],
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      int? customerId;
      if (customerPhone != null && customerPhone.isNotEmpty) {
        final c = await client.from('customers').select('id').eq('workspace_id', 1).eq('phone', customerPhone).maybeSingle();
        customerId = (c?['id'] as num?)?.toInt();
      }
      int? plotId;
      if (uniquePlotId != null && uniquePlotId.isNotEmpty) {
        final p = await client.from('plots').select('id').eq('unique_plot_id', uniquePlotId).maybeSingle();
        plotId = (p?['id'] as num?)?.toInt();
      }
      int? employeeId;
      if (employeeCode != null && employeeCode.isNotEmpty) {
        final e = await client.from('employees').select('id').eq('employee_code', employeeCode).maybeSingle();
        employeeId = (e?['id'] as num?)?.toInt();
      }
      final row = await client.from('quotations').upsert({
        'workspace_id': 1,
        'quotation_no': quotationNo.trim(),
        if (customerId != null) 'customer_id': customerId,
        if (plotId != null) 'plot_id': plotId,
        if (employeeId != null) 'employee_id': employeeId,
        'subtotal': subtotal,
        'discount_total': discountTotal,
        'tax_total': taxTotal,
        'total': total,
        'status': status,
        if (validUntil != null) 'valid_until': validUntil.toIso8601String(),
        'notes': notes,
      }, onConflict: 'quotation_no').select('id').single();

      final remoteQId = (row['id'] as num).toInt();
      if (items.isNotEmpty) {
        await client.from('quotation_items').delete().eq('quotation_id', remoteQId);
        await client.from('quotation_items').insert(
          items.map((i) => {...i, 'quotation_id': remoteQId}).toList(),
        );
      }
    } catch (e) {
      debugPrint('Supabase pushQuotation skipped: $e');
    }
  }

  Future<void> pushDeliveryOrder({
    required String deliveryNo,
    String? customerPhone,
    String? employeeCode,
    required String deliveryAddress,
    String? driverName,
    String? driverPhone,
    String? vehicleNo,
    required String status,
    DateTime? scheduledDate,
    DateTime? deliveredAt,
    String? notes,
    List<Map<String, dynamic>> items = const [],
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      int? customerId;
      if (customerPhone != null && customerPhone.isNotEmpty) {
        final c = await client.from('customers').select('id').eq('workspace_id', 1).eq('phone', customerPhone).maybeSingle();
        customerId = (c?['id'] as num?)?.toInt();
      }
      int? employeeId;
      if (employeeCode != null && employeeCode.isNotEmpty) {
        final e = await client.from('employees').select('id').eq('employee_code', employeeCode).maybeSingle();
        employeeId = (e?['id'] as num?)?.toInt();
      }
      final row = await client.from('delivery_orders').upsert({
        'workspace_id': 1,
        'delivery_no': deliveryNo.trim(),
        if (customerId != null) 'customer_id': customerId,
        if (employeeId != null) 'employee_id': employeeId,
        'delivery_address': deliveryAddress,
        'driver_name': driverName,
        'driver_phone': driverPhone,
        'vehicle_no': vehicleNo,
        'status': status,
        if (scheduledDate != null) 'scheduled_date': scheduledDate.toIso8601String(),
        if (deliveredAt != null) 'delivered_at': deliveredAt.toIso8601String(),
        'notes': notes,
      }, onConflict: 'delivery_no').select('id').single();

      final remoteDId = (row['id'] as num).toInt();
      if (items.isNotEmpty) {
        await client.from('delivery_order_items').delete().eq('delivery_order_id', remoteDId);
        await client.from('delivery_order_items').insert(
          items.map((i) => {...i, 'delivery_order_id': remoteDId}).toList(),
        );
      }
    } catch (e) {
      debugPrint('Supabase pushDeliveryOrder skipped: $e');
    }
  }

  Future<void> pushPurchaseInvoice({
    required String invoiceNo,
    String? supplierName,
    required double subtotal,
    required double taxTotal,
    required double discountTotal,
    required double total,
    required double paid,
    required String status,
    String? notes,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      int? supplierId;
      if (supplierName != null && supplierName.isNotEmpty) {
        final s = await client.from('suppliers').select('id').eq('workspace_id', 1).eq('name', supplierName).maybeSingle();
        supplierId = (s?['id'] as num?)?.toInt();
      }
      await client.from('purchase_invoices').upsert({
        'workspace_id': 1,
        'invoice_no': invoiceNo.trim(),
        if (supplierId != null) 'supplier_id': supplierId,
        'subtotal': subtotal,
        'tax_total': taxTotal,
        'discount_total': discountTotal,
        'total': total,
        'paid': paid,
        'status': status,
        'notes': notes,
      }, onConflict: 'invoice_no');
    } catch (e) {
      debugPrint('Supabase pushPurchaseInvoice skipped: $e');
    }
  }

  Future<void> pushPurchaseReturn({
    required String returnNo,
    String? supplierName,
    required double totalAmount,
    String? reason,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      int? supplierId;
      if (supplierName != null && supplierName.isNotEmpty) {
        final s = await client.from('suppliers').select('id').eq('workspace_id', 1).eq('name', supplierName).maybeSingle();
        supplierId = (s?['id'] as num?)?.toInt();
      }
      await client.from('purchase_returns').upsert({
        'workspace_id': 1,
        'return_no': returnNo.trim(),
        if (supplierId != null) 'supplier_id': supplierId,
        'total_amount': totalAmount,
        'reason': reason,
      }, onConflict: 'return_no');
    } catch (e) {
      debugPrint('Supabase pushPurchaseReturn skipped: $e');
    }
  }

  Future<void> pushShift({
    required String name,
    required String startTime,
    required String endTime,
    int breakMinutes = 60,
    int graceMinutes = 15,
    bool isOvernight = false,
    bool isActive = true,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      final existing = await client.from('shifts').select('id').eq('workspace_id', 1).eq('name', name.trim()).maybeSingle();
      final data = {
        'workspace_id': 1,
        'name': name.trim(),
        'start_time': startTime,
        'end_time': endTime,
        'break_minutes': breakMinutes,
        'grace_minutes': graceMinutes,
        'is_overnight': isOvernight,
        'is_active': isActive,
      };
      if (existing != null) {
        await client.from('shifts').update(data).eq('id', existing['id']);
      } else {
        await client.from('shifts').insert(data);
      }
    } catch (e) {
      debugPrint('Supabase pushShift skipped: $e');
    }
  }

  Future<void> pushPayrollRecord({
    required String employeeCode,
    required int month,
    required int year,
    required double basicSalary,
    required double incentiveAmount,
    required double allowances,
    required double deductions,
    required double netSalary,
    required String status,
    DateTime? paidDate,
    String? notes,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      final emp = await client.from('employees').select('id').eq('employee_code', employeeCode.trim()).maybeSingle();
      if (emp == null) return;
      final empId = (emp['id'] as num).toInt();
      final existing = await client
          .from('payroll_records')
          .select('id')
          .eq('workspace_id', 1)
          .eq('employee_id', empId)
          .eq('month', month)
          .eq('year', year)
          .maybeSingle();
      final data = {
        'workspace_id': 1,
        'employee_id': empId,
        'month': month,
        'year': year,
        'basic_salary': basicSalary,
        'incentive_amount': incentiveAmount,
        'allowances': allowances,
        'deductions': deductions,
        'net_salary': netSalary,
        'status': status,
        if (paidDate != null) 'paid_date': paidDate.toIso8601String(),
        'notes': notes,
      };
      if (existing != null) {
        await client.from('payroll_records').update(data).eq('id', existing['id']);
      } else {
        await client.from('payroll_records').insert(data);
      }
    } catch (e) {
      debugPrint('Supabase pushPayrollRecord skipped: $e');
    }
  }

  Future<void> pushSalesTarget({
    required String employeeCode,
    required int month,
    required int year,
    required double targetAmount,
    required double achievedAmount,
    required double bonusAmount,
    required String status,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      final emp = await client.from('employees').select('id').eq('employee_code', employeeCode.trim()).maybeSingle();
      if (emp == null) return;
      final empId = (emp['id'] as num).toInt();
      final existing = await client
          .from('sales_targets')
          .select('id')
          .eq('workspace_id', 1)
          .eq('employee_id', empId)
          .eq('month', month)
          .eq('year', year)
          .maybeSingle();
      final data = {
        'workspace_id': 1,
        'employee_id': empId,
        'month': month,
        'year': year,
        'target_amount': targetAmount,
        'achieved_amount': achievedAmount,
        'bonus_amount': bonusAmount,
        'status': status,
      };
      if (existing != null) {
        await client.from('sales_targets').update(data).eq('id', existing['id']);
      } else {
        await client.from('sales_targets').insert(data);
      }
    } catch (e) {
      debugPrint('Supabase pushSalesTarget skipped: $e');
    }
  }

  Future<void> pushHeldBill({
    required String holdNo,
    String? customerPhone,
    String? employeeCode,
    required String cartJson,
    required double subtotal,
    String? notes,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      final existing = await client.from('held_bills').select('id').eq('hold_no', holdNo.trim()).maybeSingle();
      final data = {
        'workspace_id': 1,
        'hold_no': holdNo.trim(),
        'cart_json': cartJson,
        'subtotal': subtotal,
        'notes': notes,
      };
      if (existing != null) {
        await client.from('held_bills').update(data).eq('id', existing['id']);
      } else {
        await client.from('held_bills').insert(data);
      }
    } catch (e) {
      debugPrint('Supabase pushHeldBill skipped: $e');
    }
  }

  Future<void> deleteHeldBillRemote(String holdNo) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('held_bills').delete().eq('hold_no', holdNo.trim());
    } catch (e) {
      debugPrint('Supabase deleteHeldBillRemote skipped: $e');
    }
  }

  Future<void> pushPayment({
    required String partyType,
    String? partyName,
    String? accountName,
    required double amount,
    required String direction,
    required String paymentMethod,
    String? referenceNo,
    String? notes,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      int? accountId;
      if (accountName != null && accountName.isNotEmpty) {
        final a = await client.from('accounts').select('id').eq('workspace_id', 1).eq('name', accountName).maybeSingle();
        accountId = (a?['id'] as num?)?.toInt();
      }
      await client.from('payments').insert({
        'workspace_id': 1,
        'party_type': partyType,
        if (accountId != null) 'account_id': accountId,
        'amount': amount,
        'direction': direction,
        'payment_method': paymentMethod,
        'reference_no': referenceNo,
        'notes': notes ?? partyName,
      });
    } catch (e) {
      debugPrint('Supabase pushPayment skipped: $e');
    }
  }

  Future<void> pushLedgerEntry({
    String? accountName,
    required String entryType,
    required String category,
    required double amount,
    String? referenceType,
    int? referenceId,
    String? description,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      int? accountId;
      if (accountName != null && accountName.isNotEmpty) {
        final a = await client.from('accounts').select('id').eq('workspace_id', 1).eq('name', accountName).maybeSingle();
        accountId = (a?['id'] as num?)?.toInt();
      }
      await client.from('ledger_entries').insert({
        'workspace_id': 1,
        if (accountId != null) 'account_id': accountId,
        'entry_type': entryType,
        'category': category,
        'amount': amount,
        'reference_type': referenceType,
        'reference_id': referenceId,
        'description': description,
      });
    } catch (e) {
      debugPrint('Supabase pushLedgerEntry skipped: $e');
    }
  }

  Future<void> pushCrmSubRecord({
    required String table,
    required Map<String, dynamic> data,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from(table).insert({'workspace_id': 1, ...data});
    } catch (e) {
      debugPrint('Supabase pushCrmSubRecord($table) skipped: $e');
    }
  }

  Future<void> pushActivityLog({
    required String username,
    required String module,
    required String action,
    required String details,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('user_activity_logs').insert({
        'workspace_id': 1,
        'username': username,
        'module': module,
        'action': action,
        'details': details,
      });
    } catch (e) {
      debugPrint('Supabase pushActivityLog skipped: $e');
    }
  }

  Future<void> pushRolePermission({
    required String role,
    required String module,
    required bool canView,
    required bool canCreate,
    required bool canEdit,
    required bool canDelete,
    required bool canApprove,
    required bool canExport,
    required bool canManageSettings,
  }) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.from('role_permissions').upsert({
        'workspace_id': 1,
        'role': role,
        'module': module,
        'can_view': canView,
        'can_create': canCreate,
        'can_edit': canEdit,
        'can_delete': canDelete,
        'can_approve': canApprove,
        'can_export': canExport,
        'can_manage_settings': canManageSettings,
      }, onConflict: 'workspace_id,role,module');
    } catch (e) {
      debugPrint('Supabase pushRolePermission skipped: $e');
    }
  }
}
