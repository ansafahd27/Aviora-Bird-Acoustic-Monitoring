import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/lora_reservation.dart';

/// Persists pending LoRa address reservations locally so provisioning can
/// resume after app restarts or AP/BLE disconnects without allocating a new address.
class LoraReservationStore {
  static const String _keyPrefix = 'aviora_pending_reservation_';

  static String _key(String orgId, String deviceType) =>
      '$_keyPrefix${orgId}_${deviceType.toUpperCase()}';

  static Future<void> save(LoraReservation reservation) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(reservation.organizationId, reservation.deviceType),
      jsonEncode(reservation.toJson()),
    );
  }

  static Future<LoraReservation?> loadPending({
    required String organizationId,
    required String deviceType,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(organizationId, deviceType));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final reservation = LoraReservation.fromJson(decoded);
      if (reservation.status == LoraReservationStatus.provisioned) {
        return null;
      }
      return reservation;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear({
    required String organizationId,
    required String deviceType,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(organizationId, deviceType));
  }
}
