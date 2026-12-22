import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/app_models.dart';
import '../../core/services/realtime_sync_service.dart';
import '../../core/services/supabase_client_provider.dart';
import '../../data/supabase/supabase_auth_repository.dart';
import '../../domain/entities/app_entities.dart';
import '../../domain/repositories/repositories.dart';

class AppState extends Equatable {
  const AppState({
    required this.settings,
    this.session,
    this.loading = false,
    this.error,
  });

  final AppSettingsModel settings;
  final AuthSession? session;
  final bool loading;
  final String? error;

  bool get isAuthenticated => session != null;

  AppState copyWith({
    AppSettingsModel? settings,
    AuthSession? session,
    bool clearSession = false,
    bool? loading,
    String? error,
    bool clearError = false,
  }) {
    return AppState(
      settings: settings ?? this.settings,
      session: clearSession ? null : session ?? this.session,
      loading: loading ?? this.loading,
      error: clearError ? null : error ?? this.error,
    );
  }

  static const initial = AppState(settings: AppSettingsModel.fallback);

  @override
  List<Object?> get props => [settings, session, loading, error];
}

class AppCubit extends Cubit<AppState> {
  AppCubit({
    required AuthRepository authRepository,
    required SettingsRepository settingsRepository,
    RealtimeSyncService? syncService,
  })  : _authRepository = authRepository,
        _settingsRepository = settingsRepository,
        _syncService = syncService,
        super(AppState.initial);

  final AuthRepository _authRepository;
  final SettingsRepository _settingsRepository;
  final RealtimeSyncService? _syncService;
  StreamSubscription<AuthState>? _authSub;

  Future<void> initialize() async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      _authSub ??= _listenAuthChanges();
      final settings = await _settingsRepository.getSettings();
      emit(state.copyWith(settings: settings, loading: false));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

  StreamSubscription<AuthState>? _listenAuthChanges() {
    try {
      return SupabaseClientProvider.client.auth.onAuthStateChange.listen((data) {
        if (data.event == AuthChangeEvent.signedOut && state.session != null) {
          _syncService?.stop();
          emit(state.copyWith(clearSession: true));
        }
      });
    } catch (_) {
      return null;
    }
  }

  Future<bool> loginCashier(String pin) async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      AuthSession? session;
      if (_authRepository is SupabaseAuthRepository) {
        session = await _authRepository.loginEmployeeWithPin(
          employeeCode: 'EMP002',
          pin: pin,
        );
      } else {
        final role = await _authRepository.loginWithPin(pin);
        if (role != null) session = AuthSession(role: role, loginTime: DateTime.now());
      }
      if (session == null) {
        emit(state.copyWith(loading: false, error: 'Invalid credentials'));
        return false;
      }
      _syncService?.startForWorkspace(session.workspaceId);
      AppSettingsModel? refreshed;
      try {
        refreshed = await _settingsRepository.getSettings();
      } catch (_) {}
      emit(state.copyWith(loading: false, session: session, settings: refreshed));
      return true;
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
      return false;
    }
  }

  Future<bool> loginEmployee({
    required EmployeeModel employee,
    required String pin,
  }) async {
    emit(state.copyWith(loading: true, clearError: true));
    final trimmed = pin.trim();
    if (trimmed.isEmpty) {
      emit(state.copyWith(loading: false, error: 'Please enter your PIN'));
      return false;
    }

    try {
      AuthSession? session;
      if (_authRepository is SupabaseAuthRepository) {
        session = await _authRepository.loginEmployeeWithPin(
          employeeId: employee.id,
          pin: trimmed,
        );
      } else {
        session = await _authRepository.loginWithCredentials(
          employee.employeeCode,
          trimmed,
        );
      }

      if (session == null) {
        emit(state.copyWith(loading: false, error: 'Invalid credentials'));
        return false;
      }

      _syncService?.startForWorkspace(session.workspaceId);
      AppSettingsModel? refreshed;
      try {
        refreshed = await _settingsRepository.getSettings();
      } catch (_) {}

      emit(
        state.copyWith(
          loading: false,
          session: session,
          settings: refreshed,
        ),
      );
      return true;
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
      return false;
    }
  }

  Future<bool> loginAdmin(String password) async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      AuthSession? session;
      if (_authRepository is SupabaseAuthRepository) {
        session = await _authRepository.loginEmployeeWithPin(
          employeeCode: 'ADMIN001',
          pin: password,
        );
        if (session != null && session.role != UserRole.admin) {
          session = null;
        }
      } else {
        final role = await _authRepository.loginAsAdmin(password);
        if (role != null) {
          session = AuthSession(
            role: role,
            loginTime: DateTime.now(),
            username: 'darvigroup@gmail.com',
            displayName: 'Darvi Administrator',
          );
        }
      }

      if (session == null) {
        emit(state.copyWith(loading: false, error: 'Invalid credentials'));
        return false;
      }

      _syncService?.startForWorkspace(session.workspaceId);
      AppSettingsModel? refreshed;
      try {
        refreshed = await _settingsRepository.getSettings();
      } catch (_) {}

      emit(
        state.copyWith(
          loading: false,
          session: session,
          settings: refreshed,
        ),
      );
      return true;
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
      return false;
    }
  }

  Future<void> logout() async {
    _syncService?.stop();
    await _authRepository.logout();
    emit(state.copyWith(clearSession: true));
  }

  @override
  Future<void> close() {
    _authSub?.cancel();
    return super.close();
  }

  Future<void> updateSettings(AppSettingsModel settings) async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      await _settingsRepository.updateSettings(settings);
      final saved = await _settingsRepository.getSettings();
      emit(state.copyWith(loading: false, settings: saved));
    } catch (e) {
      emit(state.copyWith(loading: false, error: e.toString()));
    }
  }

  Future<void> refreshSettings() async {
    final settings = await _settingsRepository.getSettings();
    emit(state.copyWith(settings: settings));
  }

  UserRole get currentRole => state.session?.role ?? UserRole.cashier;

  bool get isAdmin => currentRole == UserRole.admin;

  bool get isManagerOrAdmin => currentRole == UserRole.admin || currentRole == UserRole.manager;

  bool can(PermissionModule module, PermissionAction action) =>
      PermissionMatrix.can(currentRole, module, action);

  bool canAccessRoute(String path) => PermissionMatrix.canAccessRoute(currentRole, path);
}
