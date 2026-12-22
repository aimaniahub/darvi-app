import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

/// Centralized accessor for the initialized Supabase client and active session context.
class SupabaseClientProvider {
  const SupabaseClientProvider._();

  static bool _initialized = false;

  static Future<void> initialize() async {
    if (_initialized) return;
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.anonKey,
    );
    _initialized = true;
  }

  static SupabaseClient get client => Supabase.instance.client;

  static Session? get currentSession => client.auth.currentSession;

  static User? get currentUser => client.auth.currentUser;

  static bool get isAuthenticated => currentSession != null && currentUser != null;
}
