import 'package:flutter_test/flutter_test.dart';
import 'package:mini_pos_inventory/core/models/app_models.dart';
import 'package:mini_pos_inventory/core/state/app_cubit.dart';
import 'package:mini_pos_inventory/domain/entities/app_entities.dart';
import 'package:mini_pos_inventory/domain/repositories/repositories.dart';

class _FakeAuthRepo implements AuthRepository {
  @override
  Future<AuthSession?> loginWithCredentials(String username, String password) async {
    return AuthSession(
      role: UserRole.admin,
      loginTime: DateTime.now(),
      userId: 24,
      workspaceId: 2,
      username: username,
      displayName: 'Test Admin',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettingsRepo implements SettingsRepository {
  @override
  Future<AppSettingsModel> getSettings() async => AppSettingsModel.fallback;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Stage 2.5 PermissionMatrix & AppCubit Role Integrity', () {
    setUp(() {
      PermissionMatrix.applyOverrides([
        {'role': 'manager', 'module': 'reports', 'can_view': true, 'can_export': true},
        {'role': 'cashier', 'module': 'reports', 'can_view': false, 'can_export': false},
        {'role': 'field_officer', 'module': 'crm', 'can_view': true, 'can_create': true},
        {'role': 'agronomist', 'module': 'plots', 'can_view': true, 'can_edit': true},
      ]);
    });

    test('Each non-admin role reads its own PermissionMatrix overrides', () {
      expect(PermissionMatrix.can(UserRole.admin, PermissionModule.employees, PermissionAction.delete), isTrue);
      expect(PermissionMatrix.can(UserRole.manager, PermissionModule.reports, PermissionAction.view), isTrue);
      expect(PermissionMatrix.can(UserRole.cashier, PermissionModule.reports, PermissionAction.view), isFalse);
      expect(PermissionMatrix.can(UserRole.fieldOfficer, PermissionModule.crm, PermissionAction.create), isTrue);
      expect(PermissionMatrix.can(UserRole.agronomist, PermissionModule.plots, PermissionAction.edit), isTrue);
      expect(PermissionMatrix.can(UserRole.agronomist, PermissionModule.crm, PermissionAction.create), isFalse);
    });

    test('AppCubit.loginEmployee preserves admin role and workspaceId without downgrade', () async {
      final cubit = AppCubit(authRepository: _FakeAuthRepo(), settingsRepository: _FakeSettingsRepo());
      final adminEmp = EmployeeModel(
        id: 24,
        workspaceId: 2,
        employeeCode: 'EMP58978',
        name: 'Test Admin',
        phone: '9999999999',
        role: 'admin',
        designation: 'Administrator',
        joiningDate: DateTime(2025, 1, 1),
        loginPin: '1234',
        isActive: true,
      );

      final ok = await cubit.loginEmployee(employee: adminEmp, pin: '1234');
      expect(ok, isTrue);
      expect(cubit.state.session?.role, UserRole.admin);
      expect(cubit.state.session?.workspaceId, 2);
      expect(cubit.isAdmin, isTrue);
      await cubit.close();
    });
  });
}
