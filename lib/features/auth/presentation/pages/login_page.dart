import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/app_scope.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/state/app_cubit.dart';
import '../../../../core/widgets/widgets.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _pinController = TextEditingController(text: '1234');
  final _adminController = TextEditingController();
  int _selectedAuthTab = 0; // 0 = Employee PIN, 1 = Admin
  List<EmployeeModel> _employees = [];
  EmployeeModel? _selectedEmployee;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadEmployees());
  }

  Future<void> _loadEmployees() async {
    try {
      final list = await AppScope.of(context).employeeRepository.getEmployees(activeOnly: true);
      final nonAdmin = list.where((e) => e.role != 'admin').toList();
      if (mounted) {
        setState(() {
          _employees = nonAdmin;
          if (_employees.isNotEmpty) {
            _selectedEmployee = _employees.first;
          }
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _pinController.dispose();
    _adminController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return BlocListener<AppCubit, AppState>(
      listenWhen: (previous, current) => previous.isAuthenticated != current.isAuthenticated,
      listener: (context, state) {
        if (state.isAuthenticated) {
          context.go('/home');
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xl),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: DarviContentCard(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: BlocBuilder<AppCubit, AppState>(
                    builder: (context, state) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Brand Logo & Title
                          Center(
                            child: Image.asset(
                              'assets/darvi_logo.png',
                              height: 64,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Image.asset('assets/darvi_icon.png', height: 44, width: 44),
                                  const SizedBox(width: 10),
                                  Text(
                                    l10n.tr('appTitle'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 22,
                                      color: AppColors.primaryDark,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Center(
                            child: Text(
                              'Improving Agriculture, Improving Lives.',
                              style: TextStyle(
                                fontSize: 12,
                                fontStyle: FontStyle.italic,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.lg),

                          // Segmented Selection between Nursery and Admin
                          SegmentedButton<int>(
                            segments: const [
                              ButtonSegment(
                                value: 0,
                                icon: Icon(DarviIcons.dialpad, size: 18),
                                label: Text('Nursery'),
                              ),
                              ButtonSegment(
                                value: 1,
                                icon: Icon(DarviIcons.shield, size: 18),
                                label: Text('Administrator'),
                              ),
                            ],
                            selected: {_selectedAuthTab},
                            onSelectionChanged: (set) {
                              setState(() => _selectedAuthTab = set.first);
                            },
                          ),
                          const Gap(AppSpacing.lg),

                          if (_selectedAuthTab == 0) ...[
                            if (_employees.isNotEmpty) ...[
                              DropdownButtonFormField<EmployeeModel>(
                                value: _selectedEmployee,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: 'Select Nursery',
                                  prefixIcon: const Icon(DarviIcons.crm, size: 20),
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(
                                    borderRadius: AppRadii.md,
                                    borderSide: const BorderSide(color: AppColors.border),
                                  ),
                                ),
                                items: _employees.map((emp) {
                                  return DropdownMenuItem<EmployeeModel>(
                                    value: emp,
                                    child: Text(
                                      '${emp.name} (${emp.employeeCode})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  );
                                }).toList(),
                                onChanged: (emp) {
                                  setState(() {
                                    _selectedEmployee = emp;
                                  });
                                },
                              ),
                              const Gap(AppSpacing.md),
                            ],
                            DarviTextField(
                              controller: _pinController,
                              label: 'Nursery Password / PIN',
                              hintText: 'Enter Nursery Password or PIN',
                              prefixIcon: DarviIcons.dialpad,
                              keyboardType: TextInputType.visiblePassword,
                              obscureText: true,
                            ),
                            const Gap(AppSpacing.lg),
                            DarviPrimaryButton(
                              label: _selectedEmployee != null
                                  ? 'Continue as ${_selectedEmployee!.name}'
                                  : 'Login to Nursery',
                              icon: DarviIcons.forward,
                              loading: state.loading,
                              onPressed: state.loading
                                  ? null
                                  : () {
                                      final pin = _pinController.text.trim();
                                      if (_selectedEmployee != null) {
                                        context.read<AppCubit>().loginEmployee(
                                              employee: _selectedEmployee!,
                                              pin: pin,
                                            );
                                      } else {
                                        context.read<AppCubit>().loginCashier(pin);
                                      }
                                    },
                            ),
                          ] else ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: AppColors.primaryContainer.withValues(alpha: 0.4),
                                borderRadius: AppRadii.md,
                                border: Border.all(color: AppColors.border),
                              ),
                              child: const Row(
                                children: [
                                  Icon(DarviIcons.shield, size: 18, color: AppColors.primaryDark),
                                  Gap(8),
                                  Expanded(
                                    child: Text(
                                      'Admin Account: darvigroup@gmail.com',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primaryDark,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Gap(AppSpacing.md),
                            DarviTextField(
                              controller: _adminController,
                              label: l10n.tr('adminPassword'),
                              hintText: 'Enter administrator password',
                              prefixIcon: DarviIcons.key,
                              obscureText: true,
                            ),
                            const Gap(AppSpacing.lg),
                            DarviPrimaryButton(
                              label: l10n.tr('continueAsAdmin'),
                              icon: DarviIcons.shield,
                              loading: state.loading,
                              onPressed: state.loading
                                  ? null
                                  : () => context.read<AppCubit>().loginAdmin(_adminController.text.trim()),
                            ),
                          ],

                          if (state.error != null) ...[
                            const Gap(AppSpacing.md),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: AppColors.errorContainer,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(DarviIcons.alert, color: AppColors.error, size: 18),
                                  const Gap(8),
                                  Expanded(
                                    child: Text(
                                      l10n.tr('invalidCredentials'),
                                      style: const TextStyle(
                                        color: AppColors.errorText,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ).animate().fadeIn(duration: 300.ms).slideY(begin: 0.04, end: 0);
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
