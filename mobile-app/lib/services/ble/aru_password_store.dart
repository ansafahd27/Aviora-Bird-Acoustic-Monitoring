import 'package:shared_preferences/shared_preferences.dart';

/// Stores the last known BLE password locally for each ARU.
///
/// This keeps passwords scoped to one device and avoids retrying the firmware
/// default after an operator changes an ARU password.
class AruPasswordStore {
  const AruPasswordStore._();

  static const _prefix = 'aru_ble_password_';
  static const defaultPassword = String.fromEnvironment(
    'AVIORA_DEFAULT_BLE_PASSWORD',
    defaultValue: '',
  );
  static const _rejectedLegacyPassword = 'kln202620';

  static Future<String?> read(String deviceKey) async {
    final key = deviceKey.trim();
    if (key.isEmpty) return null;
    final preferences = await SharedPreferences.getInstance();
    final password = preferences.getString('$_prefix$key');
    if (password == _rejectedLegacyPassword) {
      await preferences.remove('$_prefix$key');
      return null;
    }
    return password;
  }

  static Future<void> write({
    required String password,
    String? deviceId,
    String? remoteId,
  }) async {
    final preferences = await SharedPreferences.getInstance();
    final keys = <String>{deviceId?.trim() ?? '', remoteId?.trim() ?? ''}
      ..remove('');
    for (final key in keys) {
      await preferences.setString('$_prefix$key', password);
    }
  }

  static Future<void> clear({String? deviceId, String? remoteId}) async {
    final preferences = await SharedPreferences.getInstance();
    final keys = <String>{deviceId?.trim() ?? '', remoteId?.trim() ?? ''}
      ..remove('');
    for (final key in keys) {
      await preferences.remove('$_prefix$key');
    }
  }
}
