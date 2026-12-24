import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Service managing Wi-Fi scanning, permissions, and AP connection assistance for
/// the Base Station AP (`Aviora-BASE001`).
class BaseWifiService {
  BaseWifiService();

  static const String defaultGatewayIp = '192.168.4.1';
  static const String baseSsidPrefix = 'Aviora-BASE';

  /// Request permissions needed for Wi-Fi AP scanning and connection on Android.
  Future<bool> requestPermissions() async {
    try {
      final locStatus = await Permission.locationWhenInUse.request();
      final nearbyStatus = await Permission.nearbyWifiDevices.request();

      // Location or nearbyWifiDevices granted is required on modern Android
      final granted = locStatus.isGranted || nearbyStatus.isGranted;
      return granted;
    } catch (e) {
      debugPrint('BaseWifiService: Permission request error: $e');
      return true; // Don't strictly block if unsupported
    }
  }

  /// Generate expected default AP SSID from a Base ID.
  /// e.g. BASE001 -> Aviora-BASE001
  static String getSsidForBaseId(String baseId) {
    final cleanId = baseId.trim().toUpperCase();
    if (cleanId.startsWith('BASE')) {
      return 'Aviora-$cleanId';
    }
    return 'Aviora-BASE$cleanId';
  }

  /// Extract Base ID from an SSID if matching the Aviora AP format.
  /// e.g. Aviora-BASE001 -> BASE001
  static String? extractBaseIdFromSsid(String ssid) {
    final clean = ssid.trim();
    if (clean.toUpperCase().startsWith('AVIORA-BASE')) {
      return clean.substring(7).toUpperCase(); // "BASE001"
    } else if (clean.toUpperCase().startsWith('AVIORA-')) {
      return clean.substring(7).toUpperCase();
    }
    return null;
  }
}
