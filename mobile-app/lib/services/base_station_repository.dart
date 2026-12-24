import 'dart:async';
import '../models/base_station.dart';
import 'api/firebase_service.dart';

class BaseStationRepository {
  BaseStationRepository({FirebaseService? firebaseService})
    : _firebase = firebaseService ?? FirebaseService.instance;

  final FirebaseService _firebase;

  /// Stream base stations scoped to the active organization.
  Stream<List<BaseStation>> streamBaseStations(String orgId) {
    if (orgId.isEmpty) return const Stream.empty();
    return _firebase.streamOrganizationBaseStations(orgId);
  }

  /// Fetch base stations once for the active organization.
  Future<List<BaseStation>> fetchBaseStations(String orgId) {
    if (orgId.isEmpty) return Future.value(<BaseStation>[]);
    return _firebase.fetchOrganizationBaseStations(orgId);
  }

  /// Atomically allocate a unique Base Station LoRa address (`0x0001`–`0x00FF`).
  Future<int> allocateBaseLoraAddress({String networkId = 'default'}) {
    return _firebase.allocateLoraAddress(
      isBaseStation: true,
      networkId: networkId,
    );
  }

  /// Check whether [baseId] is available in [orgId].
  Future<bool> isBaseIdAvailable({
    required String orgId,
    required String baseId,
  }) {
    return _firebase.isBaseIdAvailable(orgId: orgId, baseId: baseId);
  }

  /// Register a new Base Station.
  Future<void> registerBaseStation({
    required String orgId,
    required String baseId,
    required String displayName,
    String? hardwareUid,
    int? loraAddress,
    String networkId = 'default',
    String? location,
    double? latitude,
    double? longitude,
  }) {
    return _firebase.registerBaseStation(
      orgId: orgId,
      baseId: baseId,
      displayName: displayName,
      hardwareUid: hardwareUid,
      loraAddress: loraAddress,
      networkId: networkId,
      location: location,
      latitude: latitude,
      longitude: longitude,
    );
  }

  /// Update Base Station details.
  Future<void> updateBaseStation({
    required String orgId,
    required String baseId,
    required String displayName,
    String? location,
    double? latitude,
    double? longitude,
  }) {
    return _firebase.updateBaseStation(
      orgId: orgId,
      baseId: baseId,
      newDisplayName: displayName,
      location: location,
      latitude: latitude,
      longitude: longitude,
    );
  }

  /// Delete/unregister Base Station.
  Future<void> deleteBaseStation({
    required String orgId,
    required String baseId,
  }) {
    return _firebase.deleteBaseStation(orgId: orgId, baseId: baseId);
  }

  /// Sends a command (e.g. RESTART, RESET_PROVISIONING) to a base station
  Stream<String> sendCommand({
    required String orgId,
    required String baseId,
    required String command,
    required String requestedBy,
  }) {
    return _firebase.sendBaseStationCommand(
      orgId: orgId,
      baseId: baseId,
      command: command,
      requestedBy: requestedBy,
    );
  }
}
