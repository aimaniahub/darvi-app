import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_exception.dart';
import '../../core/models/app_models.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseEmployeeRepository implements EmployeeRepository {
  SupabaseClient get _sb => SupabaseClientProvider.client;

  String _newUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  EmployeeModel _mapEmployee(Map<String, dynamic> r) {
    return EmployeeModel(
      id: (r['id'] as num).toInt(),
      workspaceId: (r['workspace_id'] as num?)?.toInt() ?? 1,
      employeeCode: r['employee_code']?.toString() ?? '',
      name: r['name']?.toString() ?? '',
      phone: r['phone']?.toString() ?? '',
      email: r['email']?.toString(),
      role: r['role']?.toString() ?? 'cashier',
      designation: r['designation']?.toString() ?? 'Staff',
      department: r['department']?.toString() ?? 'Sales',
      joiningDate: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
      loginPin: '',
      baseSalary: (r['base_salary'] as num?)?.toDouble() ?? 0.0,
      isActive: r['is_active'] != false,
      shiftId: (r['shift_id'] as num?)?.toInt(),
    );
  }

  @override
  Future<List<EmployeeModel>> getEmployees({
    int workspaceId = 1,
    bool activeOnly = true,
    UserRole? callerRole,
  }) async {
    // Pre-auth login dropdown uses safe get_login_directory() RPC (no PINs/phones/emails)
    if (!SupabaseClientProvider.isAuthenticated) {
      final res = await _sb.rpc('get_login_directory');
      final list = res is List ? res : const [];
      return list.map<EmployeeModel>((item) {
        final r = Map<String, dynamic>.from(item as Map);
        return EmployeeModel(
          id: (r['id'] as num).toInt(),
          workspaceId: (r['workspace_id'] as num?)?.toInt() ?? 1,
          employeeCode: r['employee_code']?.toString() ?? '',
          name: r['name']?.toString() ?? '',
          phone: '',
          role: r['role']?.toString() ?? 'cashier',
          designation: r['designation']?.toString() ?? 'Staff',
          joiningDate: DateTime.now(),
          loginPin: '',
          isActive: true,
        );
      }).toList();
    }

    var q = _sb
        .from('employees')
        .select('id, workspace_id, employee_code, name, phone, email, role, designation, department, base_salary, is_active, shift_id, created_at')
        .eq('workspace_id', workspaceId);
    if (activeOnly) {
      q = q.eq('is_active', true);
    }
    final rows = await q.order('name');
    return rows.map<EmployeeModel>((r) => _mapEmployee(Map<String, dynamic>.from(r))).toList();
  }

  @override
  Future<EmployeeModel?> getEmployee(int id, {int? workspaceId, UserRole? callerRole}) async {
    final r = await _sb
        .from('employees')
        .select('id, workspace_id, employee_code, name, phone, email, role, designation, department, base_salary, is_active, shift_id, created_at')
        .eq('id', id)
        .maybeSingle();
    return r == null ? null : _mapEmployee(r);
  }

  @override
  Future<EmployeeModel?> getEmployeeByPin(String pin) async => null;

  @override
  Future<int> upsertEmployee(EmployeeModel employee, {UserRole? callerRole}) async {
    if (employee.id == 0) {
      final res = await _sb.functions.invoke(
        'admin-manage-employee',
        body: {
          'action': 'create_employee',
          'employeeCode': employee.employeeCode,
          'name': employee.name,
          'phone': employee.phone,
          'email': employee.email,
          'role': employee.role,
          'designation': employee.designation,
          'department': employee.department,
          'baseSalary': employee.baseSalary,
          'pin': employee.loginPin.trim().isEmpty ? '1234' : employee.loginPin.trim(),
        },
      );
      if (res.status >= 400) {
        throw AppException(res.data?['error']?.toString() ?? 'Failed to create employee');
      }
      return ((res.data?['employee']?['id']) as num?)?.toInt() ?? 0;
    }

    await _sb.from('employees').update({
      'name': employee.name,
      'phone': employee.phone,
      'email': employee.email,
      'designation': employee.designation,
      'department': employee.department,
      'base_salary': employee.baseSalary,
      'shift_id': employee.shiftId,
    }).eq('id', employee.id);

    await _sb.functions.invoke(
      'admin-manage-employee',
      body: {
        'action': 'update_role',
        'employeeId': employee.id,
        'role': employee.role,
      },
    );

    if (employee.loginPin.trim().length >= 4) {
      await updateEmployeePin(employee.id, employee.loginPin.trim());
    }
    return employee.id;
  }

  @override
  Future<void> updateEmployeePin(int employeeId, String newPin) async {
    final res = await _sb.functions.invoke(
      'admin-manage-employee',
      body: {'action': 'reset_pin', 'employeeId': employeeId, 'pin': newPin.trim()},
    );
    if (res.status >= 400) {
      throw AppException(res.data?['error']?.toString() ?? 'Failed to reset PIN');
    }
  }

  @override
  Future<void> setEmployeeStatus(int id, bool isActive, {UserRole? callerRole}) async {
    final res = await _sb.functions.invoke(
      'admin-manage-employee',
      body: {
        'action': isActive ? 'activate_employee' : 'deactivate_employee',
        'employeeId': id,
      },
    );
    if (res.status >= 400) {
      throw AppException(res.data?['error']?.toString() ?? 'Failed to change employee status');
    }
  }

  @override
  Future<bool> canDeleteEmployee(int id) async => false;

  @override
  Future<void> deleteEmployee(int id, {UserRole? callerRole}) async {
    await setEmployeeStatus(id, false, callerRole: callerRole);
  }

  @override
  Future<List<ShiftModel>> getShifts({int workspaceId = 1}) async {
    final rows = await _sb.from('shifts').select().eq('workspace_id', workspaceId).order('id');
    return rows.map<ShiftModel>((r) {
      return ShiftModel(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        name: r['name']?.toString() ?? '',
        startTime: r['start_time']?.toString() ?? '09:00',
        endTime: r['end_time']?.toString() ?? '18:00',
        breakMinutes: (r['break_minutes'] as num?)?.toInt() ?? 30,
        graceMinutes: (r['grace_minutes'] as num?)?.toInt() ?? 15,
        isOvernight: r['is_overnight'] == true,
        isActive: r['is_active'] != false,
      );
    }).toList();
  }

  @override
  Future<int> saveShift(ShiftModel shift) async {
    final payload = {
      'workspace_id': shift.workspaceId,
      'name': shift.name,
      'start_time': shift.startTime,
      'end_time': shift.endTime,
      'break_minutes': shift.breakMinutes,
      'grace_minutes': shift.graceMinutes,
      'is_overnight': shift.isOvernight,
      'is_active': shift.isActive,
    };
    if (shift.id == 0) {
      final res = await _sb.from('shifts').insert(payload).select('id').single();
      return (res['id'] as num).toInt();
    }
    await _sb.from('shifts').update(payload).eq('id', shift.id);
    return shift.id;
  }

  @override
  Future<void> deleteShift(int id) async {
    await _sb.from('shifts').delete().eq('id', id);
  }

  @override
  Future<List<AttendanceModel>> getAttendance({int workspaceId = 1, required DateTime date}) async {
    final d = date.toIso8601String().substring(0, 10);
    final rows = await _sb
        .from('attendances')
        .select()
        .eq('workspace_id', workspaceId)
        .eq('attendance_date', d)
        .order('id');
    return rows.map<AttendanceModel>((r) {
      return AttendanceModel(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        employeeId: (r['employee_id'] as num).toInt(),
        date: DateTime.tryParse(r['attendance_date']?.toString() ?? '') ?? date,
        checkInTime: DateTime.tryParse(r['check_in']?.toString() ?? ''),
        checkOutTime: DateTime.tryParse(r['check_out']?.toString() ?? ''),
        status: r['status']?.toString() ?? 'present',
        workingHours: (r['working_hours'] as num?)?.toDouble() ?? 8.0,
        shiftId: (r['shift_id'] as num?)?.toInt(),
        breakMinutes: (r['break_minutes'] as num?)?.toInt() ?? 0,
        isLate: r['is_late'] == true,
        overtimeHours: (r['overtime_hours'] as num?)?.toDouble() ?? 0.0,
      );
    }).toList();
  }

  @override
  Future<void> recordAttendance({
    int workspaceId = 1,
    required int employeeId,
    required DateTime date,
    DateTime? checkIn,
    DateTime? checkOut,
    String status = 'present',
    double workingHours = 8.0,
    String? notes,
    int? shiftId,
    int breakMinutes = 0,
    bool isLate = false,
    double overtimeHours = 0.0,
  }) async {
    final d = date.toIso8601String().substring(0, 10);
    await _sb.from('attendances').upsert({
      'workspace_id': workspaceId,
      'employee_id': employeeId,
      'attendance_date': d,
      if (checkIn != null) 'check_in': checkIn.toUtc().toIso8601String(),
      if (checkOut != null) 'check_out': checkOut.toUtc().toIso8601String(),
      'status': status,
      'working_hours': workingHours,
      if (shiftId != null) 'shift_id': shiftId,
      'break_minutes': breakMinutes,
      'is_late': isLate,
      'overtime_hours': overtimeHours,
    }, onConflict: 'employee_id,attendance_date');
  }

  @override
  Future<void> correctAttendance({
    required int attendanceId,
    required String status,
    double? workingHours,
    DateTime? checkIn,
    DateTime? checkOut,
    required String reason,
    required String correctedBy,
  }) async {
    await _sb.from('attendances').update({
      'status': status,
      if (workingHours != null) 'working_hours': workingHours,
      if (checkIn != null) 'check_in': checkIn.toUtc().toIso8601String(),
      if (checkOut != null) 'check_out': checkOut.toUtc().toIso8601String(),
      'correction_reason': reason,
    }).eq('id', attendanceId);
  }

  @override
  Future<List<AttendanceSummaryModel>> getMonthlyAttendanceSummary({
    required int month,
    required int year,
    int workspaceId = 1,
  }) async {
    final start = DateTime(year, month, 1).toIso8601String().substring(0, 10);
    final end = DateTime(year, month + 1, 0).toIso8601String().substring(0, 10);
    final emps = await getEmployees(workspaceId: workspaceId, activeOnly: false);
    final attRows = await _sb
        .from('attendances')
        .select()
        .eq('workspace_id', workspaceId)
        .gte('attendance_date', start)
        .lte('attendance_date', end);

    return emps.map((emp) {
      final mine = attRows.where((r) => (r['employee_id'] as num?)?.toInt() == emp.id).toList();
      final present = mine.where((r) => r['status'] == 'present').length;
      final absent = mine.where((r) => r['status'] == 'absent').length;
      final halfDay = mine.where((r) => r['status'] == 'half_day').length;
      final leave = mine.where((r) => r['status'] == 'leave').length;
      final overtime = mine.fold<double>(0.0, (s, r) => s + ((r['overtime_hours'] as num?)?.toDouble() ?? 0.0));
      final lateDays = mine.where((r) => r['is_late'] == true).length;
      return AttendanceSummaryModel(
        employeeId: emp.id,
        employeeName: emp.name,
        totalDays: mine.length,
        presentDays: present,
        absentDays: absent,
        halfDays: halfDay,
        leaveDays: leave,
        overtimeHours: overtime,
        lateDays: lateDays,
      );
    }).toList();
  }

  @override
  Future<List<LeaveRequestModel>> getLeaves({int? employeeId, int workspaceId = 1}) async {
    var q = _sb.from('leave_requests').select().eq('workspace_id', workspaceId);
    if (employeeId != null) q = q.eq('employee_id', employeeId);
    final rows = await q.order('id', ascending: false);
    return rows.map<LeaveRequestModel>((r) {
      return LeaveRequestModel(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        employeeId: (r['employee_id'] as num).toInt(),
        leaveType: r['leave_type']?.toString() ?? 'casual',
        startDate: DateTime.tryParse(r['start_date']?.toString() ?? '') ?? DateTime.now(),
        endDate: DateTime.tryParse(r['end_date']?.toString() ?? '') ?? DateTime.now(),
        reason: r['reason']?.toString(),
        status: r['status']?.toString() ?? 'pending',
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
      );
    }).toList();
  }

  @override
  Future<int> requestLeave(LeaveRequestModel leave) async {
    final res = await _sb.from('leave_requests').insert({
      'workspace_id': leave.workspaceId,
      'employee_id': leave.employeeId,
      'leave_type': leave.leaveType,
      'start_date': leave.startDate.toIso8601String().substring(0, 10),
      'end_date': leave.endDate.toIso8601String().substring(0, 10),
      'reason': leave.reason,
      'status': 'pending',
    }).select('id').single();
    return (res['id'] as num).toInt();
  }

  @override
  Future<void> approveLeave({required int leaveId, required bool approved, String? remarks, String? approvedBy}) async {
    await _sb.from('leave_requests').update({
      'status': approved ? 'approved' : 'rejected',
    }).eq('id', leaveId);
  }

  @override
  Future<List<HolidayModel>> getHolidays({int workspaceId = 1}) async {
    final rows = await _sb.from('holidays').select().eq('workspace_id', workspaceId).order('holiday_date');
    return rows.map<HolidayModel>((r) {
      return HolidayModel(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        name: r['name']?.toString() ?? '',
        date: r['holiday_date']?.toString() ?? '',
        description: r['description']?.toString(),
        isOptional: r['is_optional'] == true,
      );
    }).toList();
  }

  @override
  Future<int> saveHoliday(HolidayModel holiday) async {
    final res = await _sb.from('holidays').upsert({
      'workspace_id': holiday.workspaceId,
      'name': holiday.name,
      'holiday_date': holiday.date,
      'description': holiday.description,
      'is_optional': holiday.isOptional,
    }, onConflict: 'workspace_id,holiday_date').select('id').single();
    return (res['id'] as num).toInt();
  }

  @override
  Future<List<PayrollRecordModel>> getPayrollRecords({
    int workspaceId = 1,
    int? month,
    int? year,
    int? employeeId,
    UserRole? callerRole,
  }) async {
    var q = _sb.from('payroll_records').select().eq('workspace_id', workspaceId);
    if (month != null) q = q.eq('month', month);
    if (year != null) q = q.eq('year', year);
    if (employeeId != null) q = q.eq('employee_id', employeeId);
    final rows = await q.order('year', ascending: false).order('month', ascending: false);
    return rows.map<PayrollRecordModel>((r) {
      return PayrollRecordModel(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        employeeId: (r['employee_id'] as num).toInt(),
        month: (r['month'] as num).toInt(),
        year: (r['year'] as num).toInt(),
        basicSalary: (r['basic_salary'] as num?)?.toDouble() ?? 0.0,
        incentiveAmount: (r['incentive_amount'] as num?)?.toDouble() ?? 0.0,
        allowances: (r['allowances'] as num?)?.toDouble() ?? 0.0,
        deductions: (r['deductions'] as num?)?.toDouble() ?? 0.0,
        netSalary: (r['net_salary'] as num?)?.toDouble() ?? 0.0,
        status: r['status']?.toString() ?? 'draft',
        paidDate: DateTime.tryParse(r['paid_date']?.toString() ?? ''),
        notes: r['notes']?.toString(),
      );
    }).toList();
  }

  @override
  Future<int> processPayroll({
    int workspaceId = 1,
    required int employeeId,
    required int month,
    required int year,
    required double basicSalary,
    double incentiveAmount = 0.0,
    double allowances = 0.0,
    double deductions = 0.0,
    String? notes,
    UserRole? callerRole,
  }) async {
    final net = basicSalary + incentiveAmount + allowances - deductions;
    final res = await _sb.from('payroll_records').upsert({
      'workspace_id': workspaceId,
      'employee_id': employeeId,
      'month': month,
      'year': year,
      'basic_salary': basicSalary,
      'incentive_amount': incentiveAmount,
      'allowances': allowances,
      'deductions': deductions,
      'net_salary': net,
      'status': 'approved',
      'notes': notes,
    }, onConflict: 'workspace_id,employee_id,year,month').select('id').single();
    return (res['id'] as num).toInt();
  }

  @override
  Future<void> disbursePayroll({required int payrollId, required int fromAccountId, UserRole? callerRole}) async {
    await _sb.rpc('disburse_payroll', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_payroll_id': payrollId,
      'p_from_account_id': fromAccountId,
    });
  }

  @override
  Future<List<SalesTargetModel>> getSalesTargets({int? employeeId, int workspaceId = 1}) async {
    var q = _sb.from('sales_targets').select().eq('workspace_id', workspaceId);
    if (employeeId != null) q = q.eq('employee_id', employeeId);
    final rows = await q.order('start_date', ascending: false);
    return rows.map<SalesTargetModel>((r) {
      return SalesTargetModel(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        employeeId: (r['employee_id'] as num).toInt(),
        targetType: r['target_type']?.toString() ?? 'revenue',
        targetAmount: (r['target_amount'] as num?)?.toDouble() ?? 0.0,
        currentAmount: (r['current_amount'] as num?)?.toDouble() ?? 0.0,
        startDate: DateTime.tryParse(r['start_date']?.toString() ?? '') ?? DateTime.now(),
        endDate: DateTime.tryParse(r['end_date']?.toString() ?? '') ?? DateTime.now(),
        status: r['status']?.toString() ?? 'in_progress',
      );
    }).toList();
  }

  @override
  Future<int> saveSalesTarget(SalesTargetModel target) async {
    final payload = {
      'workspace_id': target.workspaceId,
      'employee_id': target.employeeId,
      'month': target.startDate.month,
      'year': target.startDate.year,
      'target_type': target.targetType,
      'target_amount': target.targetAmount,
      'current_amount': target.currentAmount,
      'achieved_amount': target.currentAmount,
      'start_date': target.startDate.toIso8601String(),
      'end_date': target.endDate.toIso8601String(),
      'status': target.status,
    };
    if (target.id == 0) {
      final res = await _sb.from('sales_targets').insert(payload).select('id').single();
      return (res['id'] as num).toInt();
    }
    await _sb.from('sales_targets').update(payload).eq('id', target.id);
    return target.id;
  }

  @override
  Future<Map<String, dynamic>> calculateSalesAttributed({
    required int employeeId,
    required DateTime startDate,
    required DateTime endDate,
    int workspaceId = 1,
  }) async {
    final rows = await _sb
        .from('sales')
        .select('total')
        .eq('workspace_id', workspaceId)
        .eq('employee_id', employeeId)
        .neq('status', 'cancelled')
        .gte('created_at', startDate.toUtc().toIso8601String())
        .lte('created_at', endDate.toUtc().toIso8601String());
    final total = rows.fold<double>(0.0, (s, r) => s + ((r['total'] as num?)?.toDouble() ?? 0.0));
    return {'total_sales': total, 'invoice_count': rows.length};
  }

  @override
  Future<double> calculateIncentivesFromSales({
    required int employeeId,
    required DateTime startDate,
    required DateTime endDate,
    int workspaceId = 1,
  }) async {
    final rows = await _sb
        .from('incentive_claims')
        .select('amount')
        .eq('workspace_id', workspaceId)
        .eq('employee_id', employeeId)
        .eq('status', 'approved');
    return rows.fold<double>(0.0, (s, r) => s + ((r['amount'] as num?)?.toDouble() ?? 0.0));
  }

  @override
  Future<Map<String, dynamic>> getEmployeeIncentiveSummary({
    required int employeeId,
    int? month,
    int? year,
    int workspaceId = 1,
  }) async {
    final now = DateTime.now();
    final targetMonth = month ?? now.month;
    final targetYear = year ?? now.year;
    final monthStart = DateTime(targetYear, targetMonth, 1);
    final monthEnd = DateTime(targetYear, targetMonth + 1, 0, 23, 59, 59);

    final claims = await _sb
        .from('incentive_claims')
        .select()
        .eq('workspace_id', workspaceId)
        .eq('employee_id', employeeId);
    double pending = 0, approved = 0, paid = 0;
    for (final c in claims) {
      final amt = (c['amount'] as num?)?.toDouble() ?? 0.0;
      final st = c['status']?.toString() ?? 'pending';
      if (st == 'pending') pending += amt;
      if (st == 'approved') approved += amt;
      if (st == 'paid') paid += amt;
    }

    final rules = await getIncentiveRules(workspaceId: workspaceId);
    final activeRules = rules
        .where((r) => r.isActive && (r.employeeId == null || r.employeeId == employeeId))
        .toList();

    final sales = await _sb
        .from('sales')
        .select('id, created_at')
        .eq('workspace_id', workspaceId)
        .eq('employee_id', employeeId)
        .eq('status', 'completed');

    final allSaleIds = sales.map<int>((s) => (s['id'] as num).toInt()).toList();
    final monthSaleIds = <int>{};
    for (final s in sales) {
      final dt = DateTime.tryParse(s['created_at']?.toString() ?? '')?.toLocal();
      if (dt != null && !dt.isBefore(monthStart) && !dt.isAfter(monthEnd)) {
        monthSaleIds.add((s['id'] as num).toInt());
      }
    }

    int unitsSoldTotal = 0;
    int unitsSoldMonth = 0;
    double incentiveEarnedTotal = 0.0;
    double incentiveEarnedMonth = 0.0;
    final breakdown = <int, Map<String, dynamic>>{};

    if (allSaleIds.isNotEmpty) {
      final items = await _sb
          .from('sale_items')
          .select('sale_id, product_id, name_snapshot, qty, line_total, products(sku)')
          .inFilter('sale_id', allSaleIds);

      for (final it in items) {
        final sId = (it['sale_id'] as num).toInt();
        final pId = (it['product_id'] as num?)?.toInt() ?? 0;
        final qty = (it['qty'] as num?)?.toInt() ?? 0;
        final rev = (it['line_total'] as num?)?.toDouble() ?? 0.0;
        final name = it['name_snapshot']?.toString() ?? 'Product';
        final prod = it['products'] is Map ? it['products'] as Map : null;
        final sku = prod?['sku']?.toString() ?? '';

        double itemInc = 0.0;
        for (final r in activeRules) {
          if (r.targetProductId != null && r.targetProductId != pId) continue;
          if (r.ruleType == 'fixed_per_product') {
            itemInc += qty * r.rewardRate;
          } else if (r.ruleType == 'percentage') {
            itemInc += (rev * r.rewardRate) / 100.0;
          }
        }

        unitsSoldTotal += qty;
        incentiveEarnedTotal += itemInc;

        if (monthSaleIds.contains(sId)) {
          unitsSoldMonth += qty;
          incentiveEarnedMonth += itemInc;
          final entry = breakdown.putIfAbsent(pId, () => {
                'productId': pId,
                'productName': name,
                'sku': sku,
                'unitsSold': 0,
                'revenue': 0.0,
                'incentiveEarned': 0.0,
              });
          entry['unitsSold'] = (entry['unitsSold'] as int) + qty;
          entry['revenue'] = (entry['revenue'] as double) + rev;
          entry['incentiveEarned'] = (entry['incentiveEarned'] as double) + itemInc;
        }
      }
    }

    return {
      'pending': pending,
      'approved': approved,
      'paid': paid,
      'total': pending + approved + paid,
      'unitsSoldMonth': unitsSoldMonth,
      'unitsSoldTotal': unitsSoldTotal,
      'incentiveEarnedMonth': incentiveEarnedMonth,
      'incentiveEarnedTotal': incentiveEarnedTotal > 0 ? incentiveEarnedTotal : (approved + paid),
      'productBreakdownMonth': breakdown.values.toList(),
    };
  }

  @override
  Future<List<IncentiveRuleModel>> getIncentiveRules({int workspaceId = 1}) async {
    final rows = await _sb.from('incentive_rules').select().eq('workspace_id', workspaceId).order('id');
    return rows.map<IncentiveRuleModel>((r) {
      return IncentiveRuleModel(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        name: r['name']?.toString() ?? '',
        ruleType: r['rule_type']?.toString() ?? 'percentage',
        rewardRate: (r['reward_rate'] as num?)?.toDouble() ?? 0.0,
        thresholdAmount: (r['threshold_amount'] as num?)?.toDouble() ?? 0.0,
        targetProductId: (r['target_product_id'] as num?)?.toInt(),
        targetCategoryId: (r['target_category_id'] as num?)?.toInt(),
        employeeId: (r['employee_id'] as num?)?.toInt(),
        isActive: r['is_active'] != false,
      );
    }).toList();
  }

  @override
  Future<int> createIncentiveRule(IncentiveRuleModel rule) async {
    final res = await _sb.from('incentive_rules').insert({
      'workspace_id': rule.workspaceId,
      'name': rule.name,
      'rule_type': rule.ruleType,
      'reward_rate': rule.rewardRate,
      'threshold_amount': rule.thresholdAmount,
      'target_product_id': rule.targetProductId,
      'target_category_id': rule.targetCategoryId,
      'employee_id': rule.employeeId,
      'is_active': rule.isActive,
    }).select('id').single();
    return (res['id'] as num).toInt();
  }

  @override
  Future<void> updateIncentiveRule(IncentiveRuleModel rule) async {
    await _sb.from('incentive_rules').update({
      'name': rule.name,
      'rule_type': rule.ruleType,
      'reward_rate': rule.rewardRate,
      'threshold_amount': rule.thresholdAmount,
      'target_product_id': rule.targetProductId,
      'target_category_id': rule.targetCategoryId,
      'employee_id': rule.employeeId,
      'is_active': rule.isActive,
    }).eq('id', rule.id);
  }

  @override
  Future<void> deleteIncentiveRule(int ruleId) async {
    await _sb.from('incentive_rules').delete().eq('id', ruleId);
  }

  @override
  Future<List<IncentiveClaimModel>> getIncentiveClaims({int workspaceId = 1, String? status}) async {
    var q = _sb.from('incentive_claims').select().eq('workspace_id', workspaceId);
    if (status != null) q = q.eq('status', status);
    final rows = await q.order('id', ascending: false);
    return rows.map<IncentiveClaimModel>((r) {
      return IncentiveClaimModel(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        employeeId: (r['employee_id'] as num).toInt(),
        saleId: (r['sale_id'] as num?)?.toInt(),
        amount: (r['amount'] as num?)?.toDouble() ?? 0.0,
        description: r['description']?.toString() ?? '',
        status: r['status']?.toString() ?? 'pending',
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
        processedAt: DateTime.tryParse(r['processed_at']?.toString() ?? ''),
      );
    }).toList();
  }

  @override
  Future<void> approveIncentiveClaim(int claimId, bool approve, {UserRole? callerRole}) async {
    await _sb.from('incentive_claims').update({
      'status': approve ? 'approved' : 'rejected',
      'processed_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', claimId);
  }

  @override
  Future<void> payoutIncentiveClaim({required int claimId, required int fromAccountId, UserRole? callerRole}) async {
    await _sb.rpc('payout_incentive_claim', params: {
      'p_idempotency_key': _newUuidV4(),
      'p_claim_id': claimId,
      'p_from_account_id': fromAccountId,
    });
  }

  @override
  Future<int> createIncentiveClaim(IncentiveClaimModel claim) async {
    final res = await _sb.from('incentive_claims').insert({
      'workspace_id': claim.workspaceId,
      'employee_id': claim.employeeId,
      'sale_id': claim.saleId,
      'amount': claim.amount,
      'description': claim.description,
      'status': claim.status,
    }).select('id').single();
    return (res['id'] as num).toInt();
  }

  @override
  Future<void> reverseIncentiveClaimForSale(int saleId, {UserRole? callerRole}) async {
    await _sb.from('incentive_claims').update({'status': 'rejected'}).eq('sale_id', saleId);
  }
}
