import 'dart:async';
import 'package:flutter/foundation.dart';

import '../models/aru_ble_status.dart';
import '../models/aru_device.dart';
import '../models/base_station.dart';
import '../models/connection_source.dart';
import '../models/device_status.dart';
import '../models/recording_schedule.dart';
import '../services/ble/aru_ble_nus_client.dart';
import '../services/ble/aru_command.dart';
import '../services/ble/ble_constants.dart';
import '../services/ble/ble_service.dart';
import '../services/ble/aru_password_store.dart';
import '../services/device_repository.dart';

class AruCloudCleanupPendingException implements Exception {
  const AruCloudCleanupPendingException(this.cause);

  final Object cause;

  @override
  String toString() => cause.toString();
}

class DeviceProvider extends ChangeNotifier {
  DeviceProvider({DeviceRepository? repository})
    : _repository = repository ?? DeviceRepository() {
    _bleSubscription = _repository.bleConnectedDevice.listen((device) {
      final previousDevice = _bleConnectedDevice;
      _bleConnectedDevice = device;

      if (device == null) {
        if (previousDevice != null) {
          _applyBleDisconnection(previousDevice);
        }
      } else {
        _mergeDevices();
      }
      notifyListeners();
    });

    // Continuously listen to BLE status notifications
    _bleStatusSubscription = _repository.bleStatusStream.listen((status) {
      if (status != null && _bleConnectedDevice != null) {
        final deviceId = _bleConnectedDevice!.id;
        final updatedStatus = _bleConnectedDevice!.status.copyWith(
          isOnline: true,
          hasTelemetry: true,
          batteryPercent: status.batteryPercent,
          batteryVoltageMv: status.batteryVoltage != null
              ? (status.batteryVoltage! * 1000).round()
              : null,
          storagePercent: status.sdFreePercent != null
              ? (100 - status.sdFreePercent!).clamp(0, 100)
              : null,
          gpsActive: status.gpsActive,
          isRecording: status.recordingState,
          firmwareVersion: status.firmwareVersion,
          configVersion: status.configVersion,
          lastCommunication: DateTime.now(),
        );
        final updated = _bleConnectedDevice!.copyWith(
          status: _bleConnectedDevice!.isCloudConnected
              ? _bleConnectedDevice!.status
              : updatedStatus,
          localBleStatus: status,
          hardwareUid: status.hardwareUid,
          loraAddress: status.loraAddress,
          networkId: status.networkId,
          organizationId: status.organizationId,
          connectionSource: _bleConnectedDevice!.isCloudConnected
              ? ConnectionSource.bleAndCloud
              : ConnectionSource.ble,
        );
        _bleConnectedDevice = updated;
        _updateDeviceInList(updated);
        _publishBleStatus(deviceId, status);
      }
      notifyListeners();
    });

    // Continuously listen to BLE scan results and scanning state so UI updates as soon as devices are found
    _scanSubscription = _repository.scanResults.listen((results) {
      _scanResults = results;
      notifyListeners();
    });

    _scanningSubscription = _repository.isScanning.listen((scanning) {
      _isScanning = scanning;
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
  String? _currentOrgId;
  final Set<String> _pendingAruCloudCleanup = <String>{};

  StreamSubscription<AruDevice?>? _bleSubscription;
  StreamSubscription<AruBleStatus?>? _bleStatusSubscription;
  StreamSubscription<List<AruDevice>>? _cloudDevicesSubscription;
  StreamSubscription<List<BleScanResult>>? _scanSubscription;
  StreamSubscription<bool>? _scanningSubscription;

  List<AruDevice> get devices => _devices;
  AruDevice? get selectedDevice => _selectedDevice;
  AruDevice? get bleConnectedDevice => _bleConnectedDevice;
  List<BleScanResult> get scanResults => _scanResults;
  bool get isScanning => _isScanning;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  AruBleStatus? get latestBleStatus => _repository.latestBleStatus;
  String? get deviceInfoString => _repository.deviceInfoString;
  bool get isBleConnected => _repository.isBleConnected;
  AruBleNusClient? get nusClient => _repository.nusClient;
  String? get currentOrgId => _currentOrgId;

  /// Sets the active organization ID and listens to its real-time ARU device stream.
  void setOrganization(String orgId) {
    if (_currentOrgId == orgId) return;
    _currentOrgId = orgId;

    _cloudDevicesSubscription?.cancel();
    _cloudDevicesSubscription = _repository
        .streamOrganizationDevices(orgId)
        .listen(
          (cloudDevices) {
            _handleCloudDevicesUpdate(cloudDevices);
          },
          onError: (error) {
            debugPrint('DeviceProvider: Cloud stream error: $error');
          },
        );

    refreshDevices();
  }

  Future<void> initialize() async {
    await refreshDevices();
  }

  void _handleCloudDevicesUpdate(List<AruDevice> cloudDevices) {
    final merged = _deduplicateDevices(
      cloudDevices.map(_applyPendingAruReset).toList(),
    );

    _devices = merged.values.toList();
    _mergeDevices();

    if (_selectedDevice != null) {
      final updated = _devices.firstWhere(
        (d) => d.id == _selectedDevice!.id,
        orElse: () => _devices.isNotEmpty ? _devices.first : _selectedDevice!,
      );
      _selectedDevice = _devices.isNotEmpty ? updated : null;
    } else if (_devices.isNotEmpty) {
      _selectedDevice = _devices.first;
    }

    notifyListeners();
  }

  Map<String, AruDevice> _deduplicateDevices(List<AruDevice> devices) {
    final merged = <String, AruDevice>{};
    for (final dev in devices) {
      String? existingKey;
      if (dev.bleRemoteId != null && dev.bleRemoteId!.isNotEmpty) {
        for (final entry in merged.entries) {
          if (entry.value.bleRemoteId == dev.bleRemoteId) {
            existingKey = entry.key;
            break;
          }
        }
      }
      if (existingKey != null) {
        merged.remove(existingKey);
      }
      merged[dev.id] = dev;
    }
    return merged;
  }

  Future<void> refreshDevices() async {
    if (_currentOrgId == null || _currentOrgId!.isEmpty) {
      if (_bleConnectedDevice != null) {
        _devices = [_bleConnectedDevice!];
        _selectedDevice = _bleConnectedDevice;
      } else {
        _devices = [];
        _selectedDevice = null;
      }
      notifyListeners();
      return;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _devices = _deduplicateDevices(
        (await _repository.loadOrganizationDevices(
          _currentOrgId!,
        )).map(_applyPendingAruReset).toList(),
      ).values.toList();

      if (_devices.isEmpty && _bleConnectedDevice != null) {
        _devices = [_bleConnectedDevice!];
      }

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
      _errorMessage = '$error';
      notifyListeners();
      rethrow;
    }
  }

  Future<void> stopBleScan() async {
    try {
      await _repository.stopBleScan();
    } catch (error) {
      debugPrint('stopBleScan error: $error');
    }
  }

  Future<AruDevice> connectBle(String remoteId, {String? password}) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      AruDevice? existing;
      for (final item in _devices) {
        if (item.bleRemoteId == remoteId) {
          existing = item;
          break;
        }
      }

      final savedPassword = await AruPasswordStore.read(
        existing?.id ?? remoteId,
      );
      final effectivePassword = password?.trim().isNotEmpty == true
          ? password!.trim()
          : (savedPassword ?? AruPasswordStore.defaultPassword);

      final device = await _repository.connectBle(
        remoteId,
        knownDeviceId: existing?.id,
        displayName: existing?.name,
        password: effectivePassword,
      );
      await AruPasswordStore.write(
        password: effectivePassword,
        deviceId: device.id,
        remoteId: device.bleRemoteId,
      );
      _bleConnectedDevice = device;
      _mergeDevices();
      _selectedDevice = _devices.firstWhere(
        (item) => item.id == device.id,
        orElse: () => device,
      );
      return device;
    } catch (error) {
      _errorMessage = 'Connection failed: $error';
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> saveBlePassword({
    required String deviceId,
    required String password,
    String? remoteId,
  }) {
    return AruPasswordStore.write(
      password: password,
      deviceId: deviceId,
      remoteId: remoteId,
    );
  }

  /// Keep the BLE connection alive and register the active BluetoothDevice into app state.
  Future<void> adoptConnectedBleDevice(
    dynamic device, {
    AruBleNusClient? nusClient,
    String? knownDeviceId,
    String? displayName,
  }) async {
    try {
      final connectedAru = await _repository.attachConnectedBleDevice(
        device,
        existingNusClient: nusClient,
        knownDeviceId: knownDeviceId,
        displayName: displayName,
      );
      _bleConnectedDevice = connectedAru;
      _mergeDevices();
      _selectedDevice = _devices.firstWhere(
        (item) => item.id == connectedAru.id,
        orElse: () => connectedAru,
      );
      notifyListeners();
    } catch (e) {
      debugPrint('Failed to adopt connected BLE device: $e');
    }
  }

  Future<void> disconnectBle() async {
    final disconnectedDevice = _bleConnectedDevice;
    await _repository.disconnectBle();
    _bleConnectedDevice = null;
    if (disconnectedDevice != null) {
      _applyBleDisconnection(disconnectedDevice);
    }
    notifyListeners();
  }

  void _applyBleDisconnection(AruDevice disconnectedDevice) {
    final index = _devices.indexWhere(
      (item) => item.id == disconnectedDevice.id,
    );
    final listedDevice = index >= 0 ? _devices[index] : disconnectedDevice;
    final remainsCloudRegistered =
        listedDevice.isCloudConnected ||
        disconnectedDevice.isCloudConnected ||
        listedDevice.organizationId != null ||
        listedDevice.registeredAt != null;

    if (remainsCloudRegistered) {
      final cloudDevice = listedDevice.copyWith(
        connectionSource: ConnectionSource.cloud,
        clearLocalBleStatus: true,
      );
      if (index >= 0) {
        _devices[index] = cloudDevice;
      } else {
        _devices.add(cloudDevice);
      }
      if (_selectedDevice?.id == disconnectedDevice.id) {
        _selectedDevice = cloudDevice;
      }
      return;
    }

    _devices.removeWhere((item) => item.id == disconnectedDevice.id);
    if (_selectedDevice?.id == disconnectedDevice.id) {
      _selectedDevice = _devices.isEmpty ? null : _devices.first;
    }
  }

  AruBleNusClient _requireConnectedNusClient(String deviceId) {
    if (!_repository.isBleConnected || _bleConnectedDevice?.id != deviceId) {
      throw StateError('Connect to this ARU over BLE before updating it.');
    }
    final client = _repository.nusClient;
    if (client == null || client.authState != AruNusAuthState.authenticated) {
      throw StateError('Authenticate this ARU over BLE before updating it.');
    }
    return client;
  }

  Future<void> testBleSpeaker(String deviceId) async {
    _requireConnectedNusClient(deviceId);
    if (AruAction.startSpeakerTest.requiresFutureFirmware) {
      throw UnsupportedError(
        'The current ARU firmware does not support the BLE speaker-test command.',
      );
    }

    throw UnsupportedError(
      'The BLE speaker-test transport is not implemented.',
    );
  }

  void _updateLocalDeviceName(String deviceId, String newName) {
    final index = _devices.indexWhere((d) => d.id == deviceId);
    if (index >= 0) {
      final updated = _devices[index].copyWith(name: newName);
      _devices[index] = updated;
      if (_selectedDevice?.id == deviceId) {
        _selectedDevice = updated;
      }
      if (_bleConnectedDevice?.id == deviceId) {
        _bleConnectedDevice = updated;
      }
      notifyListeners();
    }
  }

  Future<void> updateDeviceDisplayName(String deviceId, String newName) async {
    await _requireConnectedNusClient(deviceId).setName(newName);
    if (_currentOrgId != null && _currentOrgId!.isNotEmpty) {
      await _repository.updateAruDisplayName(
        orgId: _currentOrgId!,
        deviceId: deviceId,
        newDisplayName: newName,
      );
    }
    _updateLocalDeviceName(deviceId, newName);
  }

  Future<void> persistAruDisplayName({
    required String deviceId,
    required String displayName,
  }) async {
    final orgId = _currentOrgId;
    if (orgId == null || orgId.isEmpty) {
      throw StateError('Select an organization before saving the ARU name.');
    }
    await _repository.updateAruDisplayName(
      orgId: orgId,
      deviceId: deviceId,
      newDisplayName: displayName,
    );
  }

  Future<void> updateAruDetails({
    required String deviceId,
    required String newName,
    String? baseId,
    BaseStation? baseStation,
  }) async {
    final existingMatches = _devices.where((device) => device.id == deviceId);
    final existing = existingMatches.isNotEmpty
        ? existingMatches.first
        : (_bleConnectedDevice?.id == deviceId ? _bleConnectedDevice : null);
    final selectedBaseId = baseId?.trim();
    final nameChanged = existing == null || existing.name != newName;
    final baseChanged = existing?.baseStationId != selectedBaseId;
    final aruNusClient = nameChanged || baseChanged
        ? _requireConnectedNusClient(deviceId)
        : null;
    if (nameChanged || baseChanged) {
      if (nameChanged) await aruNusClient!.setName(newName);
    }
    int? assignedLoraAddress = existing?.loraAddress;
    String? assignedNetworkId = existing?.networkId;

    if (selectedBaseId != null && selectedBaseId.isNotEmpty) {
      final orgId = _currentOrgId;
      if (orgId == null || orgId.isEmpty) {
        throw StateError('Select an organization before assigning a Base.');
      }
      final alreadyAssigned =
          existing?.baseStationId == selectedBaseId &&
          existing?.loraAddress != null &&
          existing?.assignmentStatus == 'synced' &&
          (baseStation?.networkId == null ||
              baseStation?.networkId == existing?.networkId);
      if (alreadyAssigned) {
        await _repository.updateAru(
          orgId: orgId,
          deviceId: deviceId,
          newDisplayName: newName,
          baseId: selectedBaseId,
          loraAddress: assignedLoraAddress,
          networkId: assignedNetworkId,
          assignmentStatus: 'synced',
        );
      } else {
        if (baseStation == null || baseStation.id != selectedBaseId) {
          throw StateError(
            'The selected Base Station could not be loaded from Firebase.',
          );
        }
        final assignment = await _assignAruToBase(
          deviceId: deviceId,
          displayName: newName,
          organizationId: orgId,
          baseStation: baseStation,
          existingDevice: existing,
        );
        assignedLoraAddress = assignment.loraAddress;
        assignedNetworkId = assignment.networkId;
      }
    } else if (_currentOrgId != null && _currentOrgId!.isNotEmpty) {
      if (baseChanged) {
        final client = aruNusClient!;
        final baseCleared = await client.setBaseStation('');
        if (!baseCleared) {
          throw StateError(
            'ARU did not acknowledge clearing its Base Station.',
          );
        }
        final status = await client.getStatus();
        if (status.baseId?.trim().isNotEmpty == true) {
          throw StateError('ARU status still reports Base ${status.baseId}.');
        }
      }
      await _repository.updateAru(
        orgId: _currentOrgId!,
        deviceId: deviceId,
        newDisplayName: newName,
        baseId: baseId,
        assignmentStatus: 'unassigned',
      );
    }

    final index = _devices.indexWhere((d) => d.id == deviceId);
    if (index >= 0) {
      final updated = _devices[index].copyWith(
        name: newName,
        baseStationId: baseId,
        clearBaseStation: selectedBaseId == null || selectedBaseId.isEmpty,
        loraAddress: assignedLoraAddress,
        networkId: assignedNetworkId,
        assignmentStatus: selectedBaseId == null || selectedBaseId.isEmpty
            ? 'unassigned'
            : 'synced',
      );
      _devices[index] = updated;
      if (_selectedDevice?.id == deviceId) {
        _selectedDevice = updated;
      }
      if (_bleConnectedDevice?.id == deviceId) {
        _bleConnectedDevice = updated;
      }
      notifyListeners();
    }
  }

  Future<({int loraAddress, String networkId})> _assignAruToBase({
    required String deviceId,
    required String displayName,
    required String organizationId,
    required BaseStation baseStation,
    required AruDevice? existingDevice,
  }) async {
    final networkId = baseStation.networkId?.trim();
    final baseUid = baseStation.hardwareUid?.trim();
    final baseAddress = baseStation.loraAddress;
    if (networkId == null || networkId.isEmpty) {
      throw StateError(
        'The selected Base Station has no network ID in Firebase.',
      );
    }
    if (baseUid == null || baseUid.isEmpty) {
      throw StateError(
        'The selected Base Station has no hardware UID in Firebase.',
      );
    }
    if (baseAddress == null || baseAddress < 1 || baseAddress > 255) {
      throw StateError(
        'The selected Base Station radio address must be 1–255.',
      );
    }
    if (!_repository.isBleConnected || _bleConnectedDevice?.id != deviceId) {
      throw StateError('Connect to this ARU over BLE before assigning a Base.');
    }
    final client = _repository.nusClient;
    if (client == null) {
      throw StateError('The connected ARU does not support authenticated NUS.');
    }

    final requestId =
        'ASSIGN_${deviceId}_${DateTime.now().toUtc().microsecondsSinceEpoch}';
    final needsReservation =
        existingDevice?.loraAddress == null ||
        existingDevice?.networkId != networkId ||
        existingDevice?.assignmentStatus != 'synced';
    String? reservationId;
    var aruAddress = existingDevice?.loraAddress;
    if (needsReservation) {
      final reservation = await _repository.reserveAruLoraAddress(
        organizationId: organizationId,
        networkId: networkId,
        requestId: 'ARU_${deviceId}_$networkId'.replaceAll(
          RegExp(r'[^A-Za-z0-9_-]'),
          '_',
        ),
      );
      aruAddress = reservation.loraAddress;
      reservationId = reservation.reservationId;
    }
    if (aruAddress == null || aruAddress < 256 || aruAddress > 32767) {
      throw StateError('Firebase returned an invalid ARU radio address.');
    }

    await client.setAssignment(
      requestId: requestId,
      networkId: networkId,
      aruAddress: aruAddress,
      baseUid: baseUid,
      baseId: baseStation.id,
      baseAddress: baseAddress,
    );
    final baseSaved = await client.setBaseStation(baseStation.id);
    if (!baseSaved) {
      throw StateError('ARU did not acknowledge the Base Station assignment.');
    }
    final status = await client.getStatus();
    if (status.baseId != baseStation.id) {
      throw StateError(
        'ARU status did not confirm Base Station ${baseStation.id}.',
      );
    }
    final info = await client.getInfo();
    _verifyAruAssignmentInfo(
      info,
      networkId: networkId,
      aruAddress: aruAddress,
      baseId: baseStation.id,
      baseAddress: baseAddress,
    );

    await _repository.updateAru(
      orgId: organizationId,
      deviceId: deviceId,
      newDisplayName: displayName,
      baseId: baseStation.id,
      loraAddress: aruAddress,
      networkId: networkId,
      assignmentStatus: 'pending',
    );
    if (reservationId != null) {
      final hardwareUid =
          existingDevice?.hardwareUid ??
          _repository.latestBleStatus?.hardwareUid;
      if (hardwareUid != null && hardwareUid.isNotEmpty) {
        await _repository.bindAruLoraReservation(
          organizationId: organizationId,
          networkId: networkId,
          reservationId: reservationId,
          hardwareUid: hardwareUid,
          deviceId: deviceId,
        );
      }
      await _repository.finalizeAruLoraReservation(
        organizationId: organizationId,
        networkId: networkId,
        reservationId: reservationId,
        deviceId: deviceId,
      );
    }
    await _repository.updateAru(
      orgId: organizationId,
      deviceId: deviceId,
      newDisplayName: displayName,
      baseId: baseStation.id,
      loraAddress: aruAddress,
      networkId: networkId,
      assignmentStatus: 'synced',
    );
    return (loraAddress: aruAddress, networkId: networkId);
  }

  void _verifyAruAssignmentInfo(
    Map<String, dynamic> info, {
    required String networkId,
    required int aruAddress,
    required String baseId,
    required int baseAddress,
  }) {
    int? asInt(dynamic value) {
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value);
      return null;
    }

    final reportedAruAddress = asInt(info['aruAddress']);
    final reportedLoraAddress = asInt(info['loraAddress']);
    final matches =
        reportedAruAddress == aruAddress &&
        reportedLoraAddress == aruAddress &&
        asInt(info['baseAddress']) == baseAddress &&
        info['networkId']?.toString() == networkId &&
        info['baseId']?.toString() == baseId;
    if (!matches) {
      throw StateError(
        'ARU GET_INFO did not confirm the assigned LoRa network and addresses.',
      );
    }
  }

  bool isAruCloudCleanupPending(String deviceId) =>
      _pendingAruCloudCleanup.contains(deviceId);

  AruDevice _applyPendingAruReset(AruDevice device) =>
      _pendingAruCloudCleanup.contains(device.id)
      ? device.copyWith(clearLoraAssignment: true)
      : device;

  void _clearLocalAruAssignment(String deviceId) {
    final index = _devices.indexWhere((device) => device.id == deviceId);
    if (index >= 0) {
      _devices[index] = _devices[index].copyWith(clearLoraAssignment: true);
    }
    if (_selectedDevice?.id == deviceId) {
      _selectedDevice = _selectedDevice!.copyWith(clearLoraAssignment: true);
    }
    if (_bleConnectedDevice?.id == deviceId) {
      _bleConnectedDevice = _bleConnectedDevice!.copyWith(
        clearLoraAssignment: true,
      );
    }
  }

  Future<void> unregisterAru(String deviceId) async {
    final orgId = _currentOrgId;
    if (orgId == null || orgId.isEmpty) {
      throw StateError('No active organization session');
    }

    if (!_pendingAruCloudCleanup.contains(deviceId)) {
      if (!_repository.isBleConnected || _bleConnectedDevice?.id != deviceId) {
        throw StateError(
          'Connect to the ARU over BLE before unregistering it.',
        );
      }
      final client = _repository.nusClient;
      if (client == null || client.authState != AruNusAuthState.authenticated) {
        throw StateError('Authenticate over BLE before unregistering the ARU.');
      }

      final requestId =
          'RESET_${deviceId}_${DateTime.now().microsecondsSinceEpoch}';
      await client.resetIdentity(requestId: requestId);
      _pendingAruCloudCleanup.add(deviceId);
      _clearLocalAruAssignment(deviceId);
      await disconnectBle();
      notifyListeners();
    }

    try {
      await _repository.deleteAru(orgId: orgId, deviceId: deviceId);
    } catch (error) {
      throw AruCloudCleanupPendingException(error);
    }

    _pendingAruCloudCleanup.remove(deviceId);
    _devices.removeWhere((d) => d.id == deviceId);
    if (_selectedDevice?.id == deviceId) {
      _selectedDevice = _devices.isNotEmpty ? _devices.first : null;
    }
    if (_bleConnectedDevice?.id == deviceId) {
      await disconnectBle();
    }
    notifyListeners();
  }

  Future<void> registerDeviceWithCustomName(
    String deviceId,
    String customName, {
    String? baseId,
    String? bleRemoteId,
    String? hardwareUid,
  }) async {
    await _requireConnectedNusClient(deviceId).setName(customName);
    if (_currentOrgId != null && _currentOrgId!.isNotEmpty) {
      final existing = _devices.where((device) => device.id == deviceId);
      final knownDevice = existing.isEmpty ? null : existing.first;
      await _repository.registerAru(
        orgId: _currentOrgId!,
        deviceId: deviceId,
        displayName: customName,
        hardwareUid: knownDevice?.hardwareUid ?? hardwareUid,
        loraAddress: knownDevice?.loraAddress,
        networkId: knownDevice?.networkId ?? 'default',
        baseId: baseId,
        bleRemoteId: bleRemoteId ?? _bleConnectedDevice?.bleRemoteId,
      );
    }
    _updateLocalDeviceName(deviceId, customName);
  }

  Future<void> refreshSelectedStatus() async {
    await refreshSelectedDeviceStatus();
  }

  Future<void> fetchBleLocation(String deviceId) async {
    if (_bleConnectedDevice?.id != deviceId || !_repository.isBleConnected) {
      throw StateError('Connect to this ARU over BLE before fetching GPS.');
    }
    await _repository.fetchBleGps();
  }

  Future<void> refreshSelectedDeviceStatus() async {
    if (_selectedDevice == null) return;

    try {
      if (_bleConnectedDevice?.id == _selectedDevice!.id &&
          _repository.isBleConnected) {
        await _repository.requestBleStatus();
      } else {
        await refreshDeviceStatus(_selectedDevice!.id);
      }
    } catch (error) {
      _errorMessage = 'Status refresh failed: $error';
      notifyListeners();
    }
  }

  Future<void> refreshDeviceStatus(String deviceId) async {
    try {
      if (_bleConnectedDevice?.id == deviceId && _repository.isBleConnected) {
        await _repository.requestBleStatus();
        return;
      }

      DeviceStatus? status;
      if (_currentOrgId != null && _currentOrgId!.isNotEmpty) {
        status = await _repository.fetchRegisteredAruStatus(
          orgId: _currentOrgId!,
          deviceId: deviceId,
        );
      }
      status ??= await _repository.fetchDeviceStatus(deviceId);
      if (status == null) return;
      _updateDeviceStatus(deviceId, status);
      notifyListeners();
    } catch (error) {
      _errorMessage = 'Status refresh failed: $error';
      notifyListeners();
    }
  }

  Future<void> _publishBleStatus(String deviceId, AruBleStatus status) async {
    final orgId = _currentOrgId;
    if (orgId == null || orgId.isEmpty) return;
    try {
      await _repository.updateAruStatus(
        orgId: orgId,
        deviceId: deviceId,
        status: _bleStatusPayload(status),
      );
    } catch (error) {
      debugPrint('DeviceProvider: failed to publish BLE status: $error');
    }
  }

  Map<String, dynamic> _bleStatusPayload(AruBleStatus status) {
    final String stateCode;
    final rawState = status.deviceState?.toUpperCase() ?? '';
    if ((status.hardwareErrors ?? 0) > 0 || rawState == 'EMG') {
      stateCode = 'EMG';
    } else if (status.recordingState == true ||
        rawState == 'ACT' ||
        rawState == 'ACTIVE' ||
        rawState == 'REC') {
      stateCode = 'ACT';
    } else {
      stateCode = 'ALIVE';
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    return {
      'state': stateCode,
      'stateCode': stateCode,
      'batteryPercent': status.batteryPercent,
      'batteryVoltage': status.batteryVoltage,
      'sdFreePercent': status.sdFreePercent,
      'sdCard': status.sdFreePercent == null
          ? null
          : 100 - status.sdFreePercent!,
      'firmwareVersion': status.firmwareVersion,
      'configVersion': status.configVersion,
      'hardwareErrors': status.hardwareErrors,
      'recordingState': status.recordingState,
      'playbackState': status.playbackState,
      'gpsActive': status.gpsActive,
      'latitude': status.latitude,
      'longitude': status.longitude,
      'rtcTime': status.rtcSeconds,
      'lastSync': now,
      'lastHeartbeat': now,
      'lastCommunication': now,
      'hardwareUid': status.hardwareUid,
    }..removeWhere((key, value) => value == null);
  }

  void _updateDeviceStatus(String deviceId, DeviceStatus status) {
    final index = _devices.indexWhere((device) => device.id == deviceId);
    if (index < 0) return;
    final updated = _devices[index].copyWith(status: status);
    _devices[index] = updated;
    if (_selectedDevice?.id == deviceId) _selectedDevice = updated;
    if (_bleConnectedDevice?.id == deviceId) _bleConnectedDevice = updated;
  }

  // ---------------------------------------------------------------------------
  // Local BLE Operations
  // ---------------------------------------------------------------------------

  Future<AruBleStatus> syncBleRtc() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final status = await _repository.syncBleRtcTime();
      return status;
    } catch (e) {
      _errorMessage = 'RTC Sync failed: $e';
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<AruBleStatus> setBleRecordingDuration(int seconds) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final status = await _repository.setBleRecordingDuration(seconds);
      return status;
    } catch (e) {
      _errorMessage = 'Failed to set recording duration: $e';
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<AruBleStatus> setBleRecordingSampleRate(int sampleRateHz) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      return await _repository.setBleRecordingSampleRate(sampleRateHz);
    } catch (e) {
      _errorMessage = 'Failed to set recording sample rate: $e';
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<AruBleStatus> setBleCompleteConfiguration(
    Map<String, dynamic> configuration,
  ) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      return await _repository.setBleCompleteConfiguration(configuration);
    } catch (e) {
      _errorMessage = 'Failed to apply BLE configuration: $e';
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> setBlePlaybackConfig({
    required bool enabled,
    required int durationSec,
    required int repetitions,
    required int volume,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _repository.setBlePlaybackConfig(
        enabled: enabled,
        durationSec: durationSec,
        repetitions: repetitions,
        volume: volume,
      );
    } catch (e) {
      _errorMessage = 'Failed to set playback config: $e';
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> setBlePlaybackEnabled(bool enabled) async {
    await _repository.setBlePlaybackEnabled(enabled);
  }

  Future<void> setBlePlaybackDuration(int seconds) async {
    await _repository.setBlePlaybackDuration(seconds);
  }

  Future<void> setBlePlaybackRepetitions(int repetitions) async {
    await _repository.setBlePlaybackRepetitions(repetitions);
  }

  Future<void> setBlePlaybackVolume(int volume) async {
    await _repository.setBlePlaybackVolume(volume);
  }

  Future<AruBleStatus> setBleDutyWindow({
    required String windowId,
    required bool enabled,
    required int startHour,
    required int startMinute,
    required int endHour,
    required int endMinute,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final status = await _repository.setBleDutyWindow(
        windowId: windowId,
        enabled: enabled,
        startHour: startHour,
        startMinute: startMinute,
        endHour: endHour,
        endMinute: endMinute,
      );
      return status;
    } catch (e) {
      _errorMessage = 'Failed to set duty window: $e';
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<AruBleStatus> requestBleStatus() async {
    return await _repository.requestBleStatus();
  }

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
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      return await _repository.applyBleNvsConfiguration(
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
    } catch (error) {
      _errorMessage = 'Failed to apply ARU configuration: $error';
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> syncDevice() async {
    await syncSelectedDevice();
  }

  Future<void> rebootDevice() async {
    await rebootSelectedDevice();
  }

  void _updateDeviceInList(AruDevice updated) {
    final index = _devices.indexWhere((device) => device.id == updated.id);
    if (index >= 0) {
      _devices[index] = updated;
      if (_selectedDevice?.id == updated.id) {
        _selectedDevice = updated;
      }
      notifyListeners();
    }
  }

  Future<void> setRecording(bool enabled) async {
    await _repository.setRecording(enabled);
    await refreshSelectedDeviceStatus();
  }

  Future<void> rebootSelectedDevice() async {
    await _repository.sendBleCommand(BleConstants.commandReboot);
  }

  Future<void> syncSelectedDevice() async {
    await _repository.sendBleCommand(BleConstants.commandSync);
  }

  Future<RecordingSchedule> loadSchedule() {
    return _repository.readSchedule();
  }

  Future<void> saveSchedule(RecordingSchedule schedule) {
    return _repository.writeSchedule(schedule);
  }

  Future<void> saveWifiCredentials({
    required String ssid,
    required String password,
  }) {
    return _repository.writeWifiCredentials(ssid: ssid, password: password);
  }

  Future<void> saveLastBleConfiguration(
    Map<String, dynamic> configuration, {
    String? deviceId,
  }) async {
    AruDevice? device;
    if (deviceId == null) {
      device = _bleConnectedDevice ?? _selectedDevice;
    } else {
      for (final candidate in _devices) {
        if (candidate.id == deviceId) {
          device = candidate;
          break;
        }
      }
      if (device == null && _bleConnectedDevice?.id == deviceId) {
        device = _bleConnectedDevice;
      }
      if (device == null) {
        throw StateError(
          'ARU $deviceId is not available in this organization.',
        );
      }
    }
    final orgId = _currentOrgId;
    if (device == null || orgId == null || orgId.isEmpty) {
      if (deviceId != null) {
        throw StateError('Select an organization before saving ARU config.');
      }
      return;
    }

    await _repository.updateAruLastConfiguration(
      orgId: orgId,
      deviceId: device.id,
      configuration: configuration,
    );

    final updated = device.copyWith(
      lastConfiguration: configuration,
      lastConfigurationAt: DateTime.now(),
    );
    _updateDeviceInList(updated);
    if (_bleConnectedDevice?.id == updated.id) {
      _bleConnectedDevice = updated;
    }
  }

  Future<void> saveAruConfigurationCommand({
    required String deviceId,
    required String commandId,
    required String transport,
    required String status,
    required int requestedAt,
    required Map<String, dynamic> configuration,
    String? baseStationId,
    String? message,
    int? configVersion,
  }) async {
    final orgId = _currentOrgId;
    if (orgId == null || orgId.isEmpty) {
      throw StateError('Select an organization before saving command history.');
    }

    final command = AruConfigurationCommand(
      commandId: commandId,
      transport: transport,
      status: status,
      requestedAt: requestedAt,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      configuration: configuration,
      baseStationId: baseStationId,
      message: message,
      configVersion: configVersion,
    );
    await _repository.saveAruConfigurationCommand(
      orgId: orgId,
      deviceId: deviceId,
      command: command,
    );

    final index = _devices.indexWhere((device) => device.id == deviceId);
    if (index >= 0) {
      final history = [
        command,
        ..._devices[index].configurationCommands.where(
          (existing) => existing.commandId != commandId,
        ),
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      _updateDeviceInList(
        _devices[index].copyWith(
          configurationCommands: history.take(10).toList(),
        ),
      );
    }
    if (_bleConnectedDevice?.id == deviceId) {
      final history = [
        command,
        ..._bleConnectedDevice!.configurationCommands.where(
          (existing) => existing.commandId != commandId,
        ),
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      _bleConnectedDevice = _bleConnectedDevice!.copyWith(
        configurationCommands: history.take(10).toList(),
      );
      if (index < 0) notifyListeners();
    }
  }

  void _mergeDevices() {
    if (_bleConnectedDevice == null) return;

    final connected = _bleConnectedDevice!;
    final index = _devices.indexWhere((device) => device.id == connected.id);

    if (index >= 0) {
      final existing = _devices[index];
      final merged = connected.copyWith(
        status: existing.isCloudConnected ? existing.status : connected.status,
        hardwareUid: connected.hardwareUid ?? existing.hardwareUid,
        loraAddress: connected.loraAddress ?? existing.loraAddress,
        networkId: connected.networkId ?? existing.networkId,
        organizationId: connected.organizationId ?? existing.organizationId,
        baseStationId: connected.baseStationId ?? existing.baseStationId,
        baseStationName: connected.baseStationName ?? existing.baseStationName,
        baseHardwareUid: connected.baseHardwareUid ?? existing.baseHardwareUid,
        baseLoraAddress: connected.baseLoraAddress ?? existing.baseLoraAddress,
        assignmentStatus:
            connected.assignmentStatus ?? existing.assignmentStatus,
        connectionSource: existing.isCloudConnected
            ? ConnectionSource.bleAndCloud
            : ConnectionSource.ble,
      );
      _bleConnectedDevice = merged;
      _devices[index] = merged;
    } else {
      _devices = [connected, ..._devices];
    }

    if (_selectedDevice?.id == connected.id) {
      _selectedDevice = _devices.firstWhere(
        (device) => device.id == connected.id,
      );
    }
  }

  @override
  void dispose() {
    _bleSubscription?.cancel();
    _bleStatusSubscription?.cancel();
    _cloudDevicesSubscription?.cancel();
    _scanSubscription?.cancel();
    _scanningSubscription?.cancel();
    _repository.dispose();
    super.dispose();
  }
}
