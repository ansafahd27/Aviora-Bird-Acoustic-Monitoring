/// App-wide configuration. Set [useMockBle] to false for real Bluetooth hardware.
class AppConfig {
  /// Set to false to use real hardware Bluetooth Low Energy (flutter_blue_plus)
  static const useMockBle = false;

  /// Base URL for the backend API.
  static const apiBaseUrl = String.fromEnvironment(
    'AVIORA_API_BASE_URL',
    defaultValue: 'https://angular-replica-charm.ngrok-free.dev',
  );
}
