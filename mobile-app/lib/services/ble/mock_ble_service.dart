
import 'dart:async';
import 'dart:math';

import '../../models/aru_device.dart';
import '../../models/connection_source.dart';
import '../../models/device_status.dart';
import '../../models/recording_schedule.dart';
import 'ble_constants.dart';
import 'ble_service.dart';

/// Simulates ARU devices without physical hardware.
class MockBleService implements BleService {
  MockBleService() {
    _emitScanResults();
  }

  final Random _random = Random();

  final _scanResultsController =
  StreamController<List<BleScanResult>>.broadcast();

  final _isScanningController =
  StreamController<bool>.broadcast();

  final _connectedDeviceController =
  StreamController<AruDevice?>.broadcast();

  AruDevice? _connected;

  bool _recording = true;

  RecordingSchedule _schedule =
      RecordingSchedule.defaultSchedule;

  // Store the most recent simulated sync time.
  DateTime _lastSync =
  DateTime.now().subtract(const Duration(minutes: 12));

  // Store only the network name for mock testing.
  // No real Wi-Fi connection is established.
  String? _mockWifiSsid;

  static const _mockDevices = [
    BleScanResult(
      remoteId: 'mock-aru-01',
      name: 'ARU 01',
      rssi: -52,
    ),
    BleScanResult(
      remoteId: 'mock-aru-02',
      name: 'ARU 02',
      rssi: -67,
    ),
    BleScanResult(
      remoteId: 'mock-aru-03',
      name: 'ARU 03',
      rssi: -74,
    ),
  ];

  @override
  Stream<List<BleScanResult>> get scanResults =>
      _scanResultsController.stream;

  @override
  Stream<bool> get isScanning =>
      _isScanningController.stream;

  @override
  Stream<AruDevice?> get connectedDevice =>
      _connectedDeviceController.stream;

  void _emitScanResults() {
    _scanResultsController.add(_mockDevices);
  }

  DeviceStatus _buildStatus() {
    return DeviceStatus(
      isOnline: _connected != null,
      batteryPercent: 70 + _random.nextInt(25),
      storagePercent: 40 + _random.nextInt(40),
      gpsActive: true,
      isRecording: _recording,

      // Use the stored timestamp instead of generating
      // a time 12 minutes in the past on every refresh.
      lastSync: _lastSync,

      lastHeartbeat: DateTime.now(),

      latitude: 12.9716 + _random.nextDouble() * 0.01,
      longitude: 77.5946 + _random.nextDouble() * 0.01,

      firmwareVersion: '1.2.0-mock',

      signalStrength: -50 - _random.nextInt(20),
    );
  }

  @override
  Future<void> startScan({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    _isScanningController.add(true);

    await Future<void>.delayed(
      const Duration(seconds: 2),
    );

    _emitScanResults();

    _isScanningController.add(false);
  }

  @override
  Future<void> stopScan() async {
    _isScanningController.add(false);
  }

  @override
  Future<AruDevice> connect(String remoteId) async {
    await Future<void>.delayed(
      const Duration(milliseconds: 800),
    );

    final scanResult = _mockDevices.firstWhere(
          (device) => device.remoteId == remoteId,
      orElse: () => BleScanResult(
        remoteId: remoteId,
        name: 'ARU Device',
        rssi: -60,
      ),
    );

    _connected = AruDevice(
      id: remoteId,
      name: scanResult.name,
      bleRemoteId: remoteId,
      serialNumber:
      'SN-${remoteId.split('-').last.toUpperCase()}',
      status: _buildStatus(),
      connectionSource: ConnectionSource.ble,
    );

    // Refresh the initial status after connection.
    _connected = _connected!.copyWith(
      status: _buildStatus(),
    );

    _connectedDeviceController.add(_connected);

    return _connected!;
  }

  @override
  Future<void> disconnect() async {
    _connected = null;

    _connectedDeviceController.add(null);
  }

  @override
  Future<DeviceStatus> readStatus() async {
    if (_connected == null) {
      throw StateError('No ARU is connected.');
    }

    await Future<void>.delayed(
      const Duration(milliseconds: 400),
    );

    final status = _buildStatus();

    _connected = _connected!.copyWith(
      status: status,
    );

    _connectedDeviceController.add(_connected);

    return status;
  }

  @override
  Future<void> setRecording(bool enabled) async {
    if (_connected == null) {
      throw StateError('Connect to an ARU first.');
    }

    await Future<void>.delayed(
      const Duration(milliseconds: 300),
    );

    _recording = enabled;

    await readStatus();
  }

  @override
  Future<void> sendCommand(int command) async {
    if (_connected == null) {
      throw StateError('Connect to an ARU first.');
    }

    // Simulate command processing time.
    await Future<void>.delayed(
      const Duration(milliseconds: 500),
    );

    if (command == BleConstants.commandSync) {
      // Simulated sync completed.
      _lastSync = DateTime.now();

      // Publish the new status to the provider.
      await readStatus();

      return;
    }

    if (command == BleConstants.commandReboot) {
      // Simulated reboot disconnects BLE.
      await disconnect();

      return;
    }

    throw UnsupportedError(
      'Unsupported mock command: $command',
    );
  }

  @override
  Future<RecordingSchedule> readSchedule() async {
    await Future<void>.delayed(
      const Duration(milliseconds: 300),
    );

    return _schedule;
  }

  @override
  Future<void> writeSchedule(
      RecordingSchedule schedule,
      ) async {
    if (_connected == null) {
      throw StateError('Connect to an ARU first.');
    }

    await Future<void>.delayed(
      const Duration(milliseconds: 400),
    );

    _schedule = schedule;
  }

  @override
  Future<void> writeWifiCredentials({
    required String ssid,
    required String password,
  }) async {
    if (_connected == null) {
      throw StateError('Connect to an ARU first.');
    }

    if (ssid.trim().isEmpty) {
      throw ArgumentError('Wi-Fi network name is required.');
    }

    if (password.isEmpty) {
      throw ArgumentError('Wi-Fi password is required.');
    }

    await Future<void>.delayed(
      const Duration(milliseconds: 600),
    );

    // Mock acceptance only.
    // Do not store or log the password.
    _mockWifiSsid = ssid.trim();
  }

  @override
  void dispose() {
    _scanResultsController.close();
    _isScanningController.close();
    _connectedDeviceController.close();
  }
}