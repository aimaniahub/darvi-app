/// Supabase project configuration for Darvi Billing.
/// Project Ref: cetsckjwkcvrxkibecxj
/// Override via `--dart-define=SUPABASE_URL=...` and `--dart-define=SUPABASE_ANON_KEY=...`.
class SupabaseConfig {
  const SupabaseConfig._();

  static const String projectRef = 'cetsckjwkcvrxkibecxj';

  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://cetsckjwkcvrxkibecxj.supabase.co',
  );

  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_xnqiOfOHw0mG0Qhju5ZmQw_2JHDSUSE',
  );

  static bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;
}
