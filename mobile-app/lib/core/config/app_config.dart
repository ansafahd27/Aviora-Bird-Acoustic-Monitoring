/// App-wide configuration. Set [useMockBle] to true when developing UI
/// without physical ARU hardware.
class AppConfig {
  static const useMockBle = true;

  /// Base URL for the backend API — update when your backend team provides it.
  static const apiBaseUrl = 'https://api.example.com/v1';
}
