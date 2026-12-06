/// Public Supabase project configuration supplied at build/run time via `--dart-define`.
///
/// Note: `url` is the base project URL (without `/rest/v1/`).
/// SECURITY: Never place a `service_role` or `sb_secret_*` key in Flutter frontend code.
///
/// Local development:
///   `flutter run -d chrome --dart-define-from-file=.env`
/// Release web build:
///   `flutter build web --release --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`
class SupabaseConfig {
  static const String _rawUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _rawAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const String _rawPublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static String get url => _rawUrl.trim();

  static String get anonKey {
    final anon = _rawAnonKey.trim();
    return anon.isNotEmpty ? anon : _rawPublishableKey.trim();
  }

  static bool get isConfigured => isValidConfig(url, anonKey);

  /// Returns a developer-friendly explanation when the active configuration is
  /// missing or invalid, or `null` when it is ready to use.
  static String? get configurationError => validateConfig(url, anonKey);

  /// Validates that [projectUrl] and [publishableKey] represent a safe
  /// client-side Supabase configuration (HTTPS base URL and non-secret key).
  static bool isValidConfig(String projectUrl, String publishableKey) =>
      validateConfig(projectUrl, publishableKey) == null;

  /// Returns `null` if [projectUrl] and [publishableKey] are valid, or a clear
  /// setup/error message describing what needs to be fixed.
  static String? validateConfig(String projectUrl, String publishableKey) {
    final cleanUrl = projectUrl.trim();
    final cleanKey = publishableKey.trim();

    if (cleanUrl.isEmpty || cleanKey.isEmpty) {
      return 'Supabase is not configured yet. Copy memory_booth/.env.example to memory_booth/.env with SUPABASE_URL and SUPABASE_ANON_KEY, then run with --dart-define-from-file=.env.';
    }
    if (!cleanUrl.startsWith('https://')) {
      return 'SUPABASE_URL must be an HTTPS base project URL (for example: https://your-project-ref.supabase.co).';
    }
    if (cleanUrl.endsWith('/rest/v1') || cleanUrl.endsWith('/rest/v1/')) {
      return 'Remove "/rest/v1/" from SUPABASE_URL — use the base project URL (https://your-project-ref.supabase.co).';
    }
    if (cleanUrl.contains('YOUR_SUPABASE_URL') ||
        cleanUrl.contains('your-project')) {
      return 'Replace the placeholder SUPABASE_URL with your own Supabase project URL.';
    }
    if (cleanKey.startsWith('YOUR_') ||
        cleanKey.contains('your-publishable-key') ||
        cleanKey.contains('your-anon-key')) {
      return 'Replace the placeholder SUPABASE_ANON_KEY with your Supabase publishable or anon key.';
    }
    if (cleanKey.startsWith('sb_secret_')) {
      return 'Secret keys (sb_secret_*) must never be used in Flutter Web. Use your public publishable or anon key instead.';
    }
    return null;
  }
}
