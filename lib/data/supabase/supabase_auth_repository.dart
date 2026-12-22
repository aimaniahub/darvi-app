import 'dart:convert';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_exception.dart';
import '../../core/models/app_models.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../domain/entities/app_entities.dart';
import '../../domain/repositories/repositories.dart';

class SupabaseAuthRepository implements AuthRepository {
  SupabaseClient get _sb => SupabaseClientProvider.client;

  Future<AuthSession?> loginEmployeeWithPin({
    int? employeeId,
    String? employeeCode,
    required String pin,
  }) async {
    final res = await _sb.functions.invoke(
      'employee-pin-login',
      body: {
        if (employeeId != null) 'employeeId': employeeId,
        if (employeeCode != null) 'employeeCode': employeeCode,
        'pin': pin.trim(),
      },
    );

    if (res.status != 200 || res.data == null) {
      return null;
    }

    final map = res.data is Map<String, dynamic>
        ? res.data as Map<String, dynamic>
        : jsonDecode(res.data.toString()) as Map<String, dynamic>;

    final sessionData = map['session'] as Map<String, dynamic>?;
    final empData = map['employee'] as Map<String, dynamic>?;
    final refreshToken = sessionData?['refresh_token']?.toString();
    if (refreshToken == null || refreshToken.isEmpty || empData == null) {
      return null;
    }

    await _sb.auth.setSession(refreshToken);
    final role = UserRoleX.fromValue(empData['role']?.toString() ?? 'cashier');

    await _loadRolePermissions((empData['workspace_id'] as num?)?.toInt() ?? 1);

    return AuthSession(
      role: role,
      loginTime: DateTime.now(),
      userId: (empData['id'] as num?)?.toInt(),
      workspaceId: (empData['workspace_id'] as num?)?.toInt() ?? 1,
      username: empData['employee_code']?.toString(),
      displayName: empData['name']?.toString(),
    );
  }

  Future<void> _loadRolePermissions(int workspaceId) async {
    try {
      final rows = await _sb
          .from('role_permissions')
          .select()
          .eq('workspace_id', workspaceId);
      PermissionMatrix.applyOverrides(List<Map<String, dynamic>>.from(rows));
    } catch (_) {}
  }

  @override
  Future<UserRole?> loginWithPin(String pin) async {
    final session = await loginEmployeeWithPin(employeeCode: 'EMP002', pin: pin);
    return session?.role;
  }

  @override
  Future<UserRole?> loginAsAdmin(String password) async {
    final session = await loginEmployeeWithPin(employeeCode: 'ADMIN001', pin: password);
    return session?.role == UserRole.admin ? UserRole.admin : null;
  }

  @override
  Future<AuthSession?> loginWithCredentials(String username, String password) async {
    return loginEmployeeWithPin(employeeCode: username, pin: password);
  }

  @override
  Future<AuthSession?> loginWithUserPin(String pin) async {
    return loginEmployeeWithPin(employeeCode: 'EMP002', pin: pin);
  }

  @override
  Future<List<UserModel>> getUsers({int workspaceId = 1}) async {
    final rows = await _sb
        .from('employees')
        .select('id, workspace_id, employee_code, name, email, phone, role, is_active, created_at')
        .eq('workspace_id', workspaceId)
        .order('id');
    return rows.map<UserModel>((r) {
      return UserModel(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        name: r['name']?.toString() ?? '',
        username: r['employee_code']?.toString() ?? '',
        email: r['email']?.toString(),
        phone: r['phone']?.toString() ?? '',
        role: r['role']?.toString() ?? 'cashier',
        isActive: r['is_active'] == true,
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
      );
    }).toList();
  }

  @override
  Future<UserModel?> getUserById(int id) async {
    final r = await _sb
        .from('employees')
        .select('id, workspace_id, employee_code, name, email, phone, role, is_active, created_at')
        .eq('id', id)
        .maybeSingle();
    if (r == null) return null;
    return UserModel(
      id: (r['id'] as num).toInt(),
      workspaceId: (r['workspace_id'] as num?)?.toInt() ?? 1,
      name: r['name']?.toString() ?? '',
      username: r['employee_code']?.toString() ?? '',
      email: r['email']?.toString(),
      phone: r['phone']?.toString() ?? '',
      role: r['role']?.toString() ?? 'cashier',
      isActive: r['is_active'] == true,
      createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  @override
  Future<int> createUser(UserModel user, {String? password, String? pin}) async {
    final res = await _sb.functions.invoke(
      'admin-manage-employee',
      body: {
        'action': 'create_employee',
        'employeeCode': user.username,
        'name': user.name,
        'phone': user.phone,
        'email': user.email,
        'role': user.role,
        'pin': (pin ?? password ?? '1234').trim(),
      },
    );
    if (res.status >= 400) {
      throw AppException(res.data?['error']?.toString() ?? 'Failed to create employee');
    }
    return ((res.data?['employee']?['id']) as num?)?.toInt() ?? 0;
  }

  @override
  Future<void> updateUser(UserModel user) async {
    final res = await _sb.functions.invoke(
      'admin-manage-employee',
      body: {
        'action': 'update_role',
        'employeeId': user.id,
        'role': user.role,
      },
    );
    if (res.status >= 400) {
      throw AppException(res.data?['error']?.toString() ?? 'Failed to update user');
    }
  }

  @override
  Future<void> setUserActive(int id, bool isActive) async {
    final res = await _sb.functions.invoke(
      'admin-manage-employee',
      body: {
        'action': isActive ? 'activate_employee' : 'deactivate_employee',
        'employeeId': id,
      },
    );
    if (res.status >= 400) {
      throw AppException(res.data?['error']?.toString() ?? 'Failed to update employee status');
    }
  }

  @override
  Future<void> resetCredentials(int id, {String? password, String? pin}) async {
    final newPin = (pin ?? password ?? '').trim();
    if (newPin.length < 4) {
      throw AppException('PIN must be at least 4 characters');
    }
    final res = await _sb.functions.invoke(
      'admin-manage-employee',
      body: {
        'action': 'reset_pin',
        'employeeId': id,
        'pin': newPin,
      },
    );
    if (res.status >= 400) {
      throw AppException(res.data?['error']?.toString() ?? 'Failed to reset credentials');
    }
  }

  @override
  Future<void> logActivity({
    int workspaceId = 1,
    int? userId,
    required String username,
    required String module,
    required String action,
    required String details,
    String? ipAddress,
  }) async {
    if (!SupabaseClientProvider.isAuthenticated) return;
    await _sb.from('user_activity_logs').insert({
      'workspace_id': workspaceId,
      'username': username,
      'module': module,
      'action': action,
      'details': details,
    });
  }

  @override
  Future<List<UserActivityLog>> getActivityLogs({int workspaceId = 1, int limit = 100}) async {
    final rows = await _sb
        .from('user_activity_logs')
        .select()
        .eq('workspace_id', workspaceId)
        .order('id', ascending: false)
        .limit(limit);
    return rows.map<UserActivityLog>((r) {
      return UserActivityLog(
        id: (r['id'] as num).toInt(),
        workspaceId: (r['workspace_id'] as num?)?.toInt() ?? workspaceId,
        userId: (r['user_id'] as num?)?.toInt(),
        username: r['username']?.toString() ?? 'system',
        module: r['module']?.toString() ?? '',
        action: r['action']?.toString() ?? '',
        details: r['details']?.toString() ?? '',
        createdAt: DateTime.tryParse(r['created_at']?.toString() ?? '') ?? DateTime.now(),
      );
    }).toList();
  }

  @override
  Future<void> logout() async {
    await _sb.auth.signOut();
  }
}
