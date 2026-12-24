import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../models/aru_device.dart';
import '../../models/connection_source.dart';
import '../../models/device_status.dart';
import '../../models/recording_schedule.dart';
import 'ble_constants.dart';
import 'ble_service.dart';

class RealBleService implements BleService {
  RealBleService() {
    _scanSubscription = FlutterBluePlus.scanResults.listen(_onScanResults);
  }

  final _scanResultsController = StreamController<List<BleScanResult>>.broadcast();
  final _isScanningController = StreamController<bool>.broadcast();
  final _connectedDeviceController = StreamController<AruDevice?>.broadcast();

  StreamSubscription<List<ScanResult>>? _scanSubscription;
  BluetoothDevice? _device;
  AruDevice? _connected;

  @override
  Stream<List<BleScanResult>> get scanResults => _scanResultsController.stream;

  @override
  Stream<bool> get isScanning => _isScanningController.stream;

  @override
  Stream<AruDevice?> get connectedDevice => _connectedDeviceController.stream;

  void _onScanResults(List<ScanResult> results) {
    final mapped = results
        .where((result) {
          final name = result.device.platformName;
          return name.isNotEmpty &&
              name.toUpperCase().startsWith(BleConstants.deviceNamePrefix);
        })
        .map(
          (result) => BleScanResult(
            remoteId: result.device.remoteId.str,
            name: result.device.platformName,
            rssi: result.rssi,
          ),
        )
        .toList();

    _scanResultsController.add(mapped);
  }

  @override
  Future<void> startScan({Duration timeout = const Duration(seconds: 10)}) async {
    if (await FlutterBluePlus.isSupported == false) {
      throw UnsupportedError('Bluetooth is not supported on this device.');
    }

    await stopScan();
    _isScanningController.add(true);

    await FlutterBluePlus.startScan(timeout: timeout);
    _isScanningController.add(false);
  }

  @override
  Future<void> stopScan() async {
    if (FlutterBluePlus.isScanningNow) {
      await FlutterBluePlus.stopScan();
    }
    _isScanningController.add(false);
  }

  @override
  Future<AruDevice> connect(String remoteId) async {
    await stopScan();
    _device = BluetoothDevice.fromId(remoteId);
    await _device!.connect(autoConnect: false);

    final name = _device!.platformName.isNotEmpty
        ? _device!.platformName
        : 'ARU Device';

    _connected = AruDevice(
      id: remoteId,
      name: name,
      bleRemoteId: remoteId,
      serialNumber: remoteId.substring(remoteId.length - 8),
      status: await readStatus(),
      connectionSource: ConnectionSource.ble,
    );

    _connectedDeviceController.add(_connected);
    return _connected!;
  }

  @override
  Future<void> disconnect() async {
    await _device?.disconnect();
    _device = null;
    _connected = null;
    _connectedDeviceController.add(null);
  }

  Future<List<BluetoothCharacteristic>> _getCharacteristics() async {
    final device = _device;
    if (device == null) {
      throw StateError('No BLE device connected.');
    }

    final services = await device.discoverServices();
    final characteristics = <BluetoothCharacteristic>[];

    for (final service in services) {
      if (service.uuid.str.toUpperCase() ==
          BleConstants.aruServiceUuid.toUpperCase()) {
        characteristics.addAll(service.characteristics);
      }
    }

    if (characteristics.isEmpty) {
      throw StateError(
        'ARU service not found. Confirm firmware UUIDs match ble_constants.dart.',
      );
    }

    return characteristics;
  }

  Future<BluetoothCharacteristic?> _findCharacteristic(String uuid) async {
    final characteristics = await _getCharacteristics();
    for (final characteristic in characteristics) {
      if (characteristic.uuid.str.toUpperCase() == uuid.toUpperCase()) {
        return characteristic;
      }
    }
    return null;
  }

  Future<int> _readInt(String uuid) async {
    final characteristic = await _findCharacteristic(uuid);
    if (characteristic == null) return 0;
    final value = await characteristic.read();
    if (value.isEmpty) return 0;
    return value.first;
  }

  @override
  Future<DeviceStatus> readStatus() async {
    if (_device == null) {
      return DeviceStatus.offline();
    }

    try {
      final battery = await _readInt(BleConstants.batteryCharacteristicUuid);
      final storage = await _readInt(BleConstants.storageCharacteristicUuid);
      final gpsRaw = await _readInt(BleConstants.gpsCharacteristicUuid);
      final recordingRaw =
          await _readInt(BleConstants.recordingControlUuid);

      final status = DeviceStatus(
        isOnline: true,
        batteryPercent: battery.clamp(0, 100),
        storagePercent: storage.clamp(0, 100),
        gpsActive: gpsRaw > 0,
        isRecording: recordingRaw == BleConstants.recordStart,
        lastHeartbeat: DateTime.now(),
        firmwareVersion: 'unknown',
      );

      if (_connected != null) {
        _connected = _connected!.copyWith(status: status);
        _connectedDeviceController.add(_connected);
      }

      return status;
    } catch (error) {
      debugPrint('BLE status read failed: $error');
      return DeviceStatus.offline();
    }
  }

  @override
  Future<void> setRecording(bool enabled) async {
    final characteristic =
        await _findCharacteristic(BleConstants.recordingControlUuid);
    if (characteristic == null) return;

    await characteristic.write(
      [enabled ? BleConstants.recordStart : BleConstants.recordStop],
      withoutResponse: false,
    );
    await readStatus();
  }

  @override
  Future<void> sendCommand(int command) async {
    final characteristic =
        await _findCharacteristic(BleConstants.commandCharacteristicUuid);
    if (characteristic == null) return;
    await characteristic.write([command], withoutResponse: false);
  }

  @override
  Future<RecordingSchedule> readSchedule() async {
    final characteristic =
        await _findCharacteristic(BleConstants.configCharacteristicUuid);
    if (characteristic == null) {
      return RecordingSchedule.defaultSchedule;
    }

    final value = await characteristic.read();
    if (value.length < 5) {
      return RecordingSchedule.defaultSchedule;
    }

    return RecordingSchedule(
      startHour: value[0],
      startMinute: value[1],
      endHour: value[2],
      endMinute: value[3],
      enabled: value[4] == 1,
    );
  }

  @override
  Future<void> writeSchedule(RecordingSchedule schedule) async {
    final characteristic =
        await _findCharacteristic(BleConstants.configCharacteristicUuid);
    if (characteristic == null) return;

    await characteristic.write(
      [
        schedule.startHour,
        schedule.startMinute,
        schedule.endHour,
        schedule.endMinute,
        schedule.enabled ? 1 : 0,
      ],
      withoutResponse: false,
    );
  }

  @override
  Future<void> writeWifiCredentials({
    required String ssid,
    required String password,
  }) async {
    final characteristic =
        await _findCharacteristic(BleConstants.configCharacteristicUuid);
    if (characteristic == null) return;

    final payload = <int>[
      ...ssid.codeUnits,
      0,
      ...password.codeUnits,
    ];
    await characteristic.write(payload, withoutResponse: false);
  }

  @override
  void dispose() {
    _scanSubscription?.cancel();
    _scanResultsController.close();
    _isScanningController.close();
    _connectedDeviceController.close();
  }
}
