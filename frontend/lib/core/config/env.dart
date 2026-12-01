/// The app is fully local-first: no remote service receives merchant data.
/// The base URL is intentionally empty; supply API_BASE_URL only for development.
class Env {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );
}
