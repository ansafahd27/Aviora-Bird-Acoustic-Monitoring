
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/aru_device.dart';
import '../models/device_status.dart';
import '../models/recording_schedule.dart';
import '../services/ble/ble_constants.dart';
import '../services/ble/ble_service.dart';
import '../services/device_repository.dart';

class DeviceProvider extends ChangeNotifier {
  DeviceProvider({DeviceRepository? repository})
      : _repository = repository ?? DeviceRepository() {
    _bleSubscription =
        _repository.bleConnectedDevice.listen((device) {
          final previousDevice = _bleConnectedDevice;

          _bleConnectedDevice = device;

          if (device == null) {
            // Remove the previously connected BLE device.
            if (previousDevice != null) {
              _devices.removeWhere(
                    (item) => item.id == previousDevice.id,
              );

              // Do not keep displaying its old Online status.
              if (_selectedDevice?.id == previousDevice.id) {
                _selectedDevice =
                _devices.isNotEmpty ? _devices.first : null;
              }
            }
          } else {
            _mergeDevices();
          }

          notifyListeners();
        });
  }

  final DeviceRepository _repository;

  List<AruDevice> _devices = [];
  AruDevice? _selectedDevice;
  AruDevice? _bleConnectedDevice;

  List<BleScanResult> _scanResults = [];

  bool _isScanning = false;
  bool _isLoading = false;

  String? _errorMessage;

  StreamSubscription<AruDevice?>? _bleSubscription;
  StreamSubscription<List<BleScanResult>>? _scanSubscription;
  StreamSubscription<bool>? _scanningSubscription;

  List<AruDevice> get devices => _devices;

  AruDevice? get selectedDevice => _selectedDevice;

  AruDevice? get bleConnectedDevice => _bleConnectedDevice;

  List<BleScanResult> get scanResults => _scanResults;

  bool get isScanning => _isScanning;

  bool get isLoading => _isLoading;

  String? get errorMessage => _errorMessage;

  Future<void> initialize() async {
    await refreshDevices();

    _scanSubscription ??=
        _repository.scanResults.listen((results) {
          _scanResults = results;
          notifyListeners();
        });

    _scanningSubscription ??=
        _repository.isScanning.listen((scanning) {
          _isScanning = scanning;
          notifyListeners();
        });
  }

  Future<void> refreshDevices() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _devices = await _repository.loadAllDevices();

      // Keep an actively connected BLE device in the list.
      if (_devices.isEmpty && _bleConnectedDevice != null) {
        _devices = [_bleConnectedDevice!];
      }

      // FIX: Clear stale selected-device information.
      if (_devices.isEmpty) {
        _selectedDevice = null;
      } else {
        final previousSelectedId = _selectedDevice?.id;

        _selectedDevice = _devices.firstWhere(
              (device) => device.id == previousSelectedId,
          orElse: () => _devices.first,
        );
      }
    } catch (error) {
      _errorMessage = 'Failed to load devices: $error';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void selectDevice(String deviceId) {
    if (_devices.isEmpty) return;

    _selectedDevice = _devices.firstWhere(
          (device) => device.id == deviceId,
      orElse: () => _devices.first,
    );

    notifyListeners();
  }

  Future<void> startBleScan() async {
    _errorMessage = null;
    notifyListeners();

    try {
      await _repository.startBleScan();
    } catch (error) {
      _errorMessage = 'Scan failed: $error';
      notifyListeners();
    }
  }

  Future<void> connectBle(String remoteId) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final device = await _repository.connectBle(remoteId);

      _bleConnectedDevice = device;

      await refreshDevices();

      _selectedDevice = device;
    } catch (error) {
      _errorMessage = 'Connection failed: $error';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> disconnectBle() async {
    await _repository.disconnectBle();

    _bleConnectedDevice = null;

    await refreshDevices();

    notifyListeners();
  }

  Future<DeviceStatus?> refreshSelectedStatus() async {
    if (_selectedDevice == null) return null;

    try {
      if (_selectedDevice!.isBleConnected) {
        final status = await _repository.refreshBleStatus();

        _selectedDevice =
            _selectedDevice!.copyWith(status: status);

        _mergeDevices();

        notifyListeners();

        return status;
      }
    } catch (error) {
      _errorMessage = 'Status refresh failed: $error';
      notifyListeners();
    }

    return null;
  }

  Future<void> setRecording(bool enabled) async {
    await _repository.setRecording(enabled);
    await refreshSelectedStatus();
  }

  Future<void> rebootDevice() async {
    await _repository.sendBleCommand(
      BleConstants.commandReboot,
    );

    await refreshDevices();
  }

  Future<void> syncDevice() async {
    await _repository.sendBleCommand(
      BleConstants.commandSync,
    );

    await refreshSelectedStatus();
  }

  Future<RecordingSchedule> loadSchedule() {
    return _repository.readSchedule();
  }

  Future<void> saveSchedule(
      RecordingSchedule schedule,
      ) {
    return _repository.writeSchedule(schedule);
  }

  Future<void> saveWifiCredentials({
    required String ssid,
    required String password,
  }) {
    return _repository.writeWifiCredentials(
      ssid: ssid,
      password: password,
    );
  }

  void _mergeDevices() {
    if (_bleConnectedDevice == null) return;

    final connected = _bleConnectedDevice!;

    final index = _devices.indexWhere(
          (device) => device.id == connected.id,
    );

    if (index >= 0) {
      _devices[index] = connected;
    } else {
      _devices = [connected, ..._devices];
    }

    // Ensure the selected device receives updated status too.
    if (_selectedDevice?.id == connected.id) {
      _selectedDevice = connected;
    }
  }

  @override
  void dispose() {
    _bleSubscription?.cancel();
    _scanSubscription?.cancel();
    _scanningSubscription?.cancel();

    _repository.dispose();

    super.dispose();
  }
}