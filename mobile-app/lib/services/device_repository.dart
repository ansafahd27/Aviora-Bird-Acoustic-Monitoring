import 'dart:async';

import '../../models/aru_ble_status.dart';
import '../../models/aru_device.dart';
import '../../models/connection_source.dart';
import '../../models/device_status.dart';
import '../../models/lora_reservation.dart';
import '../../models/recording_schedule.dart';
import 'api/firebase_service.dart';
import 'ble/aru_ble_nus_client.dart';
import 'ble/ble_service.dart';

class DeviceRepository {
  DeviceRepository({BleService? bleService, FirebaseService? firebaseService})
    : _ble = bleService ?? BleService(),
      _firebase = firebaseService ?? FirebaseService.instance;

  final BleService _ble;
  final FirebaseService _firebase;

  Stream<List<BleScanResult>> get scanResults => _ble.scanResults;
  Stream<bool> get isScanning => _ble.isScanning;
  Stream<AruDevice?> get bleConnectedDevice => _ble.connectedDevice;
  Stream<AruBleStatus?> get bleStatusStream => _ble.bleStatusStream;

  AruBleStatus? get latestBleStatus => _ble.latestBleStatus;
  String? get deviceInfoString => _ble.deviceInfoString;
  bool get isBleConnected => _ble.isConnected;
  AruBleNusClient? get nusClient => _ble.nusClient;

  /// Real-time ARU device stream for the active organization.
  Stream<List<AruDevice>> streamOrganizationDevices(String orgId) {
    if (orgId.isEmpty) return const Stream.empty();
    return _firebase.streamOrganizationArus(orgId);
  }

  /// Real-time status stream for a single device.
  Stream<DeviceStatus?> streamDeviceStatus(String deviceId) =>
      _firebase.streamDeviceStatus(deviceId);

  Future<DeviceStatus?> fetchDeviceStatus(String deviceId) async {
    if (deviceId.isEmpty) return null;
    try {
      return await _firebase
          .streamDeviceStatus(deviceId)
          .first
          .timeout(const Duration(seconds: 5));
    } on TimeoutException {
      return null;
    }
  }

  Future<DeviceStatus?> fetchRegisteredAruStatus({
    required String orgId,
    required String deviceId,
  }) => _firebase.fetchRegisteredAruStatus(orgId: orgId, deviceId: deviceId);

  Future<void> updateAruStatus({
    required String orgId,
    required String deviceId,
    required Map<String, dynamic> status,
  }) => _firebase.updateAruStatus(
    orgId: orgId,
    deviceId: deviceId,
    status: status,
  );

  Future<void> saveAruConfigurationCommand({
    required String orgId,
    required String deviceId,
    required AruConfigurationCommand command,
  }) => _firebase.saveAruConfigurationCommand(
    orgId: orgId,
    deviceId: deviceId,
    command: command,
  );

  Future<List<AruDevice>> loadOrganizationDevices(String orgId) async {
    if (orgId.isEmpty) return [];

    List<AruDevice> cloudDevices = [];
    try {
      cloudDevices = await _firebase.fetchOrganizationArus(orgId);
    } catch (_) {}

    AruDevice? bleDevice;
    try {
      bleDevice = await _ble.connectedDevice.first.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () => null,
      );
    } catch (_) {
      bleDevice = null;
    }

    if (bleDevice == null) return cloudDevices;

    final merged = <String, AruDevice>{};
    for (final d in cloudDevices) {
      merged[d.id] = d;
    }

    final existing = merged[bleDevice.id];
    merged[bleDevice.id] = existing != null
        ? existing.copyWith(
            bleRemoteId: bleDevice.bleRemoteId ?? existing.bleRemoteId,
            localBleStatus: bleDevice.localBleStatus ?? existing.localBleStatus,
            connectionSource: ConnectionSource.bleAndCloud,
          )
        : bleDevice.copyWith(connectionSource: ConnectionSource.ble);

    return merged.values.toList();
  }

  Future<LoraReservation> reserveAruLoraAddress({
    required String organizationId,
    required String networkId,
    required String requestId,
  }) => _firebase.reserveLoraAddress(
    organizationId: organizationId,
    networkId: networkId,
    isBaseStation: false,
    requestId: requestId,
  );

  Future<void> bindAruLoraReservation({
    required String organizationId,
    required String networkId,
    required String reservationId,
    required String hardwareUid,
    required String deviceId,
  }) => _firebase.bindReservationToHardwareUid(
    organizationId: organizationId,
    networkId: networkId,
    reservationId: reservationId,
    hardwareUid: hardwareUid,
    deviceId: deviceId,
  );

  Future<void> finalizeAruLoraReservation({
    required String organizationId,
    required String networkId,
    required String reservationId,
    required String deviceId,
  }) => _firebase.finalizeReservation(
    organizationId: organizationId,
    networkId: networkId,
    reservationId: reservationId,
    deviceId: deviceId,
  );

  /// Check whether [deviceId] is available in [orgId].
  Future<bool> isAruIdAvailable({
    required String orgId,
    required String deviceId,
  }) => _firebase.isAruIdAvailable(orgId: orgId, deviceId: deviceId);

  Future<void> registerAru({
    required String orgId,
    required String deviceId,
    required String displayName,
    String? hardwareUid,
    int? loraAddress,
    String networkId = 'default',
    String? baseId,
    String? bleRemoteId,
  }) => _firebase.registerAru(
    orgId: orgId,
    deviceId: deviceId,
    displayName: displayName,
    hardwareUid: hardwareUid,
    loraAddress: loraAddress,
    networkId: networkId,
    baseId: baseId,
    bleRemoteId: bleRemoteId,
  );

  Future<void> updateAruDisplayName({
    required String orgId,
    required String deviceId,
    required String newDisplayName,
  }) => _firebase.updateAruDisplayName(
    orgId: orgId,
    deviceId: deviceId,
    newDisplayName: newDisplayName,
  );

  Future<void> startBleScan() => _ble.startScan();
  Future<void> stopBleScan() => _ble.stopScan();
  Future<AruDevice> connectBle(
    String remoteId, {
    String? knownDeviceId,
    String? displayName,
    String? password,
  }) => _ble.connectWithOptions(
    remoteId,
    knownDeviceId: knownDeviceId,
    displayName: displayName,
    password: password,
  );
  Future<AruDevice> attachConnectedBleDevice(
    dynamic device, {
    AruBleNusClient? existingNusClient,
    String? knownDeviceId,
    String? displayName,
  }) => _ble.attachConnectedDevice(
    device,
    existingNusClient: existingNusClient,
    knownDeviceId: knownDeviceId,
    displayName: displayName,
  );
  Future<void> disconnectBle() => _ble.disconnect();

  /// Update ARU display name and assigned base station.
  Future<void> updateAru({
    required String orgId,
    required String deviceId,
    required String newDisplayName,
    String? baseId,
    int? loraAddress,
    String? networkId,
    String? assignmentStatus,
  }) => _firebase.updateAru(
    orgId: orgId,
    deviceId: deviceId,
    newDisplayName: newDisplayName,
    baseId: baseId,
    loraAddress: loraAddress,
    networkId: networkId,
    assignmentStatus: assignmentStatus,
  );

  /// Unregister/delete an ARU.
  Future<void> deleteAru({required String orgId, required String deviceId}) =>
      _firebase.deleteAru(orgId: orgId, deviceId: deviceId);

  // Local BLE Operations
  Future<AruBleStatus> requestBleStatus() => _ble.requestStatus();
  Future<AruBleStatus> fetchBleGps() => _ble.fetchGps();
  Future<AruBleStatus> syncBleRtcTime() => _ble.syncRtcTime();
  Future<AruBleStatus> setBleRecordingDuration(int seconds) =>
      _ble.setRecordingDuration(seconds);
  Future<AruBleStatus> setBleRecordingSampleRate(int sampleRateHz) =>
      _ble.setRecordingSampleRate(sampleRateHz);
  Future<AruBleStatus> setBleCompleteConfiguration(
    Map<String, dynamic> configuration,
  ) => _ble.setCompleteConfiguration(configuration);
  Future<void> setBlePlaybackConfig({
    required bool enabled,
    required int durationSec,
    required int repetitions,
    required int volume,
  }) => _ble.setPlaybackConfig(
    enabled: enabled,
    durationSec: durationSec,
    repetitions: repetitions,
    volume: volume,
  );
  Future<void> setBlePlaybackEnabled(bool enabled) =>
      _ble.setPlaybackEnabled(enabled);
  Future<void> setBlePlaybackDuration(int seconds) =>
      _ble.setPlaybackDuration(seconds);
  Future<void> setBlePlaybackRepetitions(int repetitions) =>
      _ble.setPlaybackRepetitions(repetitions);
  Future<void> setBlePlaybackVolume(int volume) =>
      _ble.setPlaybackVolume(volume);
  Future<AruBleStatus> setBleDutyWindow({
    required String windowId,
    required bool enabled,
    required int startHour,
    required int startMinute,
    required int endHour,
    required int endMinute,
  }) => _ble.setDutyWindow(
    windowId: windowId,
    enabled: enabled,
    startHour: startHour,
    startMinute: startMinute,
    endHour: endHour,
    endMinute: endMinute,
  );

  Future<AruBleStatus> applyBleNvsConfiguration({
    required int recordSeconds,
    required int sampleRateHz,
    required bool filterEnabled,
    required int filterHighPassHz,
    required int filterLowPassHz,
    required bool playbackEnabled,
    required int playbackSeconds,
    required int playbackRepetitions,
    required int playbackVolume,
    required Map<String, Map<String, dynamic>> dutyWindows,
  }) => _ble.applyNvsConfiguration(
    recordSeconds: recordSeconds,
    sampleRateHz: sampleRateHz,
    filterEnabled: filterEnabled,
    filterHighPassHz: filterHighPassHz,
    filterLowPassHz: filterLowPassHz,
    playbackEnabled: playbackEnabled,
    playbackSeconds: playbackSeconds,
    playbackRepetitions: playbackRepetitions,
    playbackVolume: playbackVolume,
    dutyWindows: dutyWindows,
  );

  Future<DeviceStatus> refreshBleStatus() => _ble.readStatus();
  Future<void> setRecording(bool enabled) => _ble.setRecording(enabled);
  Future<void> sendBleCommand(int command) => _ble.sendCommand(command);
  Future<RecordingSchedule> readSchedule() => _ble.readSchedule();
  Future<void> writeSchedule(RecordingSchedule schedule) =>
      _ble.writeSchedule(schedule);
  Future<void> writeWifiCredentials({
    required String ssid,
    required String password,
  }) => _ble.writeWifiCredentials(ssid: ssid, password: password);

  Future<void> updateAruLastConfiguration({
    required String orgId,
    required String deviceId,
    required Map<String, dynamic> configuration,
  }) => _firebase.updateAruLastConfiguration(
    orgId: orgId,
    deviceId: deviceId,
    configuration: configuration,
  );

  void dispose() => _ble.dispose();
}
