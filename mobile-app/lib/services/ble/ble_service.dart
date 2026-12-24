import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../../models/aru_ble_status.dart';
import '../../models/aru_device.dart';
import '../../models/connection_source.dart';
import '../../models/device_status.dart';
import '../../models/recording_schedule.dart';
import 'aru_ble_nus_client.dart';
import 'ble_constants.dart';

// ---------------------------------------------------------------------------
// BleScanResult — a single discovered BLE device during a scan.
// ---------------------------------------------------------------------------
class BleScanResult {
  const BleScanResult({
    required this.remoteId,
    required this.name,
    required this.rssi,
    this.isAvioraAru = false,
  });

  final String remoteId;
  final String name;
  final int rssi;

  /// True when the device matches the Aviora ARU naming convention or UUID.
  final bool isAvioraAru;
}

// ---------------------------------------------------------------------------
// BleService — handles all BLE scanning, connection, and GATT operations
// against real hardware using flutter_blue_plus.
// ---------------------------------------------------------------------------
class BleService {
  BleService({bool listenForScanResults = true}) {
    if (listenForScanResults) {
      _scanSubscription = FlutterBluePlus.scanResults.listen(_onScanResults);
    }
  }

  final _scanResultsController =
      StreamController<List<BleScanResult>>.broadcast();
  final _isScanningController = StreamController<bool>.broadcast();
  final _connectedDeviceController = StreamController<AruDevice?>.broadcast();
  final _bleStatusController = StreamController<AruBleStatus?>.broadcast();

  StreamSubscription<List<ScanResult>>? _scanSubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionStateSubscription;
  StreamSubscription<List<int>>? _statusNotificationSubscription;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _commandChar;
  BluetoothCharacteristic? _statusChar;
  BluetoothCharacteristic? _deviceInfoChar;

  // NUS (Nordic UART Service v1.2.0)
  BluetoothCharacteristic? _nusRxChar;
  BluetoothCharacteristic? _nusTxChar;
  AruBleNusClient? _nusClient;

  AruDevice? _connected;
  AruBleStatus? _latestBleStatus;
  String? _deviceInfoString;

  Stream<List<BleScanResult>> get scanResults => _scanResultsController.stream;
  Stream<bool> get isScanning => _isScanningController.stream;
  Stream<AruDevice?> get connectedDevice => _connectedDeviceController.stream;
  Stream<AruBleStatus?> get bleStatusStream => _bleStatusController.stream;

  AruBleStatus? get latestBleStatus => _latestBleStatus;
  String? get deviceInfoString => _deviceInfoString;
  bool get isConnected => _connected != null;
  AruBleNusClient? get nusClient => _nusClient;

  // ---------------------------------------------------------------------------
  // Scan
  // ---------------------------------------------------------------------------

  void _onScanResults(List<ScanResult> results) {
    final mapped = results.map((result) {
      final rawName = result.device.platformName.isNotEmpty
          ? result.device.platformName
          : (result.advertisementData.advName.isNotEmpty
                ? result.advertisementData.advName
                : '');
      final displayName = rawName.isNotEmpty
          ? rawName
          : (result.advertisementData.serviceUuids.any(
                  (u) =>
                      u.str.toUpperCase() ==
                          BleConstants.nusServiceUuid.toUpperCase() ||
                      u.str.toUpperCase() ==
                          BleConstants.aruServiceUuid.toUpperCase() ||
                      u.str.toUpperCase() ==
                          BleConstants.legacyAruServiceUuid.toUpperCase(),
                )
                ? BleConstants.nusDeviceName
                : 'Unnamed BLE Device');
      final hasService = result.advertisementData.serviceUuids.any(
        (u) =>
            u.str.toUpperCase() == BleConstants.nusServiceUuid.toUpperCase() ||
            u.str.toUpperCase() == BleConstants.aruServiceUuid.toUpperCase() ||
            u.str.toUpperCase() ==
                BleConstants.legacyAruServiceUuid.toUpperCase(),
      );

      final upperName = displayName.toUpperCase();
      final isAviora =
          hasService ||
          upperName.contains('AVIORA') ||
          upperName.contains('ARU') ||
          upperName == BleConstants.nusDeviceName.toUpperCase() ||
          upperName.startsWith(BleConstants.targetDevicePrefix.toUpperCase());

      return BleScanResult(
        remoteId: result.device.remoteId.str,
        name: displayName,
        rssi: result.rssi,
        isAvioraAru: isAviora,
      );
    }).toList();

    // Aviora units at the top; within each group, sorted by RSSI descending.
    mapped.sort((a, b) {
      if (a.isAvioraAru && !b.isAvioraAru) return -1;
      if (!a.isAvioraAru && b.isAvioraAru) return 1;
      return b.rssi.compareTo(a.rssi);
    });

    _scanResultsController.add(mapped);
  }

  Future<void> startScan({Duration timeout = BleConstants.scanTimeout}) async {
    if (await FlutterBluePlus.isSupported == false) {
      throw UnsupportedError('Bluetooth is not supported on this device.');
    }

    final adapterState = await FlutterBluePlus.adapterState.first;
    if (adapterState != BluetoothAdapterState.on) {
      throw StateError(
        'Bluetooth is currently disabled. Please turn on Bluetooth.',
      );
    }

    await stopScan();
    _isScanningController.add(true);

    try {
      // Run open scan without withServices filter to guarantee discovery of
      // peripherals that advertise name in scan response or omit service UUID from advertisement packet.
      await FlutterBluePlus.startScan(
        timeout: timeout,
        androidScanMode: AndroidScanMode.lowLatency,
      );
    } catch (_) {
      try {
        await FlutterBluePlus.startScan(timeout: timeout);
      } finally {
        _isScanningController.add(false);
      }
    } finally {
      _isScanningController.add(false);
    }
  }

  Future<void> stopScan() async {
    if (FlutterBluePlus.isScanningNow) {
      await FlutterBluePlus.stopScan();
    }
    _isScanningController.add(false);
  }

  // ---------------------------------------------------------------------------
  // Connection & GATT Characteristic Discovery
  // ---------------------------------------------------------------------------

  Future<AruDevice> connect(String remoteId) async {
    return connectWithOptions(remoteId);
  }

  Future<AruDevice> connectWithOptions(
    String remoteId, {
    String? knownDeviceId,
    String? displayName,
    String? password,
  }) async {
    await stopScan();

    // FlutterBluePlus can keep the peripheral connected at the platform
    // level after a screen is closed. Reuse that connection instead of
    // issuing a second connect to the same ARU.
    if (_device?.remoteId.str.toLowerCase() == remoteId.toLowerCase() &&
        _connected != null) {
      try {
        final state = await _device!.connectionState
            .firstWhere(
              (value) =>
                  value == BluetoothConnectionState.connected ||
                  value == BluetoothConnectionState.disconnected,
            )
            .timeout(const Duration(seconds: 2));
        if (state == BluetoothConnectionState.connected) {
          if (_nusClient != null) {
            if (password?.isNotEmpty == true &&
                _nusClient!.authState != AruNusAuthState.authenticated) {
              await _nusClient!.authenticate(password!);
            }
            if (_nusClient!.authState == AruNusAuthState.authenticated) {
              try {
                await requestStatus();
              } catch (e) {
                debugPrint('BLE: Reconnect status refresh failed: $e');
              }
            }
          }
          return _connected!;
        }
      } catch (_) {
        _cleanupConnection();
      }
    }

    // A disconnect callback can arrive slightly after FlutterBluePlus has
    // completed the local disconnect call. Clear any previous NUS client and
    // characteristics before discovering the new connection.
    if (_device != null || _nusClient != null) {
      try {
        await _device?.disconnect();
      } catch (_) {}
      _cleanupConnection();
    }

    AruDevice? connected;
    Object? connectionError;
    for (var attempt = 0; attempt < 2; attempt++) {
      _device = BluetoothDevice.fromId(remoteId);
      _listenForConnectionState(_device!);
      try {
        await _device!.connect(
          timeout: const Duration(seconds: 15),
          autoConnect: false,
        );
        connected = await attachConnectedDevice(
          _device!,
          knownDeviceId: knownDeviceId,
          displayName: displayName,
        );
        break;
      } catch (error) {
        connectionError = error;
        try {
          await _device?.disconnect();
        } catch (_) {}
        _cleanupConnection();
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
    }
    if (connected == null) throw connectionError!;

    if (_nusClient != null && password != null && password.isNotEmpty) {
      try {
        final authState = await _nusClient!.authenticate(password);
        if (authState != AruNusAuthState.authenticated) {
          throw StateError('ARU BLE authentication failed: ${authState.name}');
        }
      } catch (_) {
        await disconnect();
        rethrow;
      }
      if (knownDeviceId == null) {
        try {
          final reportedId = await _nusClient!.getPermanentDeviceId();
          if (reportedId.trim().isNotEmpty) {
            _connected = _connected?.copyWith(id: reportedId.trim());
            _connectedDeviceController.add(_connected);
          }
        } catch (e) {
          debugPrint('BLE: Could not refresh permanent ID after auth: $e');
        }
      }
      try {
        await requestStatus();
      } catch (e) {
        debugPrint('BLE: Initial NUS status request failed: $e');
      }
    }

    return _connected ?? connected;
  }

  /// Attach an already connected BluetoothDevice to the BleService, discover services,
  /// and hold the connection active in the app lifecycle.
  Future<AruDevice> attachConnectedDevice(
    BluetoothDevice device, {
    AruBleNusClient? existingNusClient,
    String? knownDeviceId,
    String? displayName,
  }) async {
    _device = device;

    _listenForConnectionState(_device!);

    // Request the larger MTU used by firmware JSON status/config responses.
    try {
      await _device!
          .requestMtu(BleConstants.preferredMtu)
          .timeout(const Duration(seconds: 4), onTimeout: () => 23);
      debugPrint('BLE: Requested MTU ${BleConstants.preferredMtu}');
    } catch (e) {
      debugPrint('BLE: MTU request unsupported or failed: $e');
    }

    if (existingNusClient != null) {
      _nusClient = existingNusClient;
    }

    // Discover GATT services.
    final services = await _device!.discoverServices();

    BluetoothService? nusService;
    BluetoothService? aruService;
    for (final s in services) {
      final sUuid = s.uuid.str.toUpperCase();
      if (sUuid == BleConstants.nusServiceUuid.toUpperCase()) {
        nusService = s;
      } else if (sUuid == BleConstants.aruServiceUuid.toUpperCase() ||
          sUuid == BleConstants.legacyAruServiceUuid.toUpperCase()) {
        aruService = s;
      }
    }

    // If NUS service is discovered (v1.2.0 firmware)
    if (nusService != null && _nusClient == null) {
      _nusRxChar = null;
      _nusTxChar = null;
      for (final c in nusService.characteristics) {
        final cUuid = c.uuid.str.toUpperCase();
        if (cUuid == BleConstants.nusRxCharacteristicUuid.toUpperCase()) {
          _nusRxChar = c;
        } else if (cUuid ==
            BleConstants.nusTxCharacteristicUuid.toUpperCase()) {
          _nusTxChar = c;
        }
      }

      if (_nusRxChar != null && _nusTxChar != null) {
        try {
          await _nusTxChar!.setNotifyValue(true);
        } catch (e) {
          debugPrint('BLE: Error subscribing to NUS TX notifications: $e');
        }
        _nusClient = AruBleNusClient(
          device: _device!,
          rxChar: _nusRxChar!,
          txChar: _nusTxChar!,
        );
        debugPrint('BLE: Initialized AruBleNusClient with NUS RX/TX');
      }
    }

    // If legacy/proto service is discovered
    if (aruService != null) {
      for (final c in aruService.characteristics) {
        final cUuid = c.uuid.str.toUpperCase();
        if (cUuid == BleConstants.commandCharacteristicUuid.toUpperCase()) {
          _commandChar = c;
        } else if (cUuid ==
            BleConstants.statusCharacteristicUuid.toUpperCase()) {
          _statusChar = c;
        } else if (cUuid ==
            BleConstants.deviceInfoCharacteristicUuid.toUpperCase()) {
          _deviceInfoChar = c;
        }
      }

      // Subscribe to Status notifications
      if (_statusChar != null) {
        try {
          await _statusChar!.setNotifyValue(true);
          _statusNotificationSubscription?.cancel();
          _statusNotificationSubscription = _statusChar!.onValueReceived.listen(
            (bytes) {
              final str = utf8.decode(bytes, allowMalformed: true).trim();
              if (str.isNotEmpty) {
                _onStatusReceived(str);
              }
            },
          );
        } catch (e) {
          debugPrint('BLE: Warning subscribing to status notify: $e');
        }
      }

      // Read Device Info
      if (_deviceInfoChar != null) {
        try {
          final infoBytes = await _deviceInfoChar!.read().timeout(
            const Duration(seconds: 5),
            onTimeout: () => [],
          );
          _deviceInfoString = utf8
              .decode(infoBytes, allowMalformed: true)
              .trim();
          debugPrint('BLE Device Info read: "$_deviceInfoString"');
        } catch (e) {
          debugPrint('BLE: Error reading device info: $e');
        }
      }

      // Request initial status via 'GET'
      if (_commandChar != null) {
        try {
          await writeCommand(BleConstants.cmdGet);
        } catch (e) {
          debugPrint('BLE: Error sending initial GET: $e');
        }
      }
    }

    final rawName = _device!.platformName.isNotEmpty
        ? _device!.platformName
        : (displayName?.trim().isNotEmpty == true
              ? displayName!.trim()
              : BleConstants.nusDeviceName);

    final assignedAruId = knownDeviceId?.trim();
    final aruId = assignedAruId?.isNotEmpty == true
        ? assignedAruId!
        : _device!.remoteId.str;
    var hardwareUid = _latestBleStatus?.hardwareUid;
    if (assignedAruId?.isNotEmpty != true && _nusClient != null) {
      try {
        final reportedId = await _nusClient!.getPermanentDeviceId();
        if (reportedId.trim().isNotEmpty) {
          hardwareUid = reportedId.trim();
        }
      } catch (e) {
        debugPrint('BLE: Could not read factory NUS hardware UID: $e');
      }
    }

    _connected = AruDevice(
      id: aruId,
      name: displayName?.trim().isNotEmpty == true
          ? displayName!.trim()
          : rawName,
      hardwareUid: hardwareUid,
      loraAddress: _latestBleStatus?.loraAddress,
      networkId: _latestBleStatus?.networkId,
      organizationId: _latestBleStatus?.organizationId,
      bleRemoteId: _device!.remoteId.str,
      status: DeviceStatus(
        isOnline: true,
        batteryPercent: _latestBleStatus?.batteryPercent,
        storagePercent: _latestBleStatus?.sdFreePercent != null
            ? (100 - _latestBleStatus!.sdFreePercent!)
            : null,
        gpsActive:
            _latestBleStatus?.gpsActive ??
            (_latestBleStatus?.latitude != null &&
                _latestBleStatus?.longitude != null),
        latitude: _latestBleStatus?.latitude,
        longitude: _latestBleStatus?.longitude,
        isRecording: false,
        lastSync: DateTime.now(),
        lastHeartbeat: DateTime.now(),
        firmwareVersion: _latestBleStatus?.firmwareVersion ?? '1.2.0',
        hasTelemetry: _latestBleStatus != null,
      ),
      connectionSource: ConnectionSource.ble,
    );

    _connectedDeviceController.add(_connected);
    return _connected!;
  }

  void _onStatusReceived(String raw) {
    debugPrint('BLE Status notification received: "$raw"');
    try {
      final parsed = AruBleStatus.parse(raw);
      _latestBleStatus = parsed;
      _bleStatusController.add(parsed);

      if (_connected != null) {
        _connected = _connected!.copyWith(
          status: _connected!.status.copyWith(
            batteryPercent: parsed.batteryPercent,
            storagePercent: parsed.sdFreePercent != null
                ? (100 - parsed.sdFreePercent!)
                : null,
            firmwareVersion:
                parsed.firmwareVersion ?? _connected!.status.firmwareVersion,
            gpsActive:
                parsed.gpsActive ??
                (parsed.latitude != null && parsed.longitude != null),
            latitude: parsed.latitude,
            longitude: parsed.longitude,
            lastSync: DateTime.now(),
            hasTelemetry: true,
          ),
        );
        _connectedDeviceController.add(_connected);
      }
    } catch (e) {
      debugPrint('Error parsing status: $e');
    }
  }

  /// Sends a raw string command to the Command characteristic.
  Future<void> writeCommand(String command) async {
    if (_commandChar == null) {
      if (_nusClient != null) {
        await _nusClient!.sendRawCommand(command);
        return;
      }
      throw StateError(
        'Command characteristic not discovered on connected device.',
      );
    }
    final bytes = utf8.encode(command);
    await _commandChar!
        .write(bytes, withoutResponse: false)
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () =>
              throw TimeoutException('Command write timed out: $command'),
        );
    debugPrint('BLE Command sent: "$command"');
  }

  /// Sends a command and waits for an updated status notification matching expectation, with timeout.
  Future<AruBleStatus> sendCommandWithStatusAck(
    String command, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final completer = Completer<AruBleStatus>();

    final sub = bleStatusStream.listen((status) {
      if (status != null && !completer.isCompleted) {
        completer.complete(status);
      }
    });

    try {
      await writeCommand(command);
      if (_nusClient != null) {
        // NUS firmware sends the acknowledgement as a plain token and then
        // exposes the resulting values through the normal GET snapshot.
        await Future.delayed(const Duration(milliseconds: 250));
        final status = await _nusClient!.getStatus();
        _applyStatus(status);
        return status;
      }
      return await completer.future.timeout(
        timeout,
        onTimeout: () {
          if (_latestBleStatus != null) return _latestBleStatus!;
          throw TimeoutException(
            'No status notification received from ARU after "$command".',
          );
        },
      );
    } finally {
      await sub.cancel();
    }
  }

  /// Synchronize the ARU RTC clock to phone's current UTC Unix epoch seconds.
  Future<AruBleStatus> syncRtcTime() async {
    final nowSeconds = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final cmd = BleConstants.cmdTime(nowSeconds);
    if (_nusClient == null) return await sendCommandWithStatusAck(cmd);

    await writeCommand(cmd);
    await Future.delayed(const Duration(milliseconds: 300));
    try {
      final status = await _nusClient!.getStatus();
      _applyStatus(status);
      return status;
    } on TimeoutException {
      final status =
          (_latestBleStatus ??
                  AruBleStatus.parse('id=${_connected?.id ?? 'ARU'}'))
              .copyWith(rtcSeconds: nowSeconds, lastSyncedAt: DateTime.now());
      _applyStatus(status);
      return status;
    }
  }

  /// Set recording duration in seconds (1–3600).
  Future<AruBleStatus> setRecordingDuration(int seconds) async {
    if (seconds < 1 || seconds > 3600) {
      throw ArgumentError(
        'Recording duration must be between 1 and 3600 seconds.',
      );
    }

    return await sendCommandWithStatusAck(BleConstants.cmdRecordSec(seconds));
  }

  /// Set the lossless PCM recording sample rate supported by the ARU.
  Future<AruBleStatus> setRecordingSampleRate(int sampleRateHz) async {
    if (![16000, 32000, 44100, 48000].contains(sampleRateHz)) {
      throw ArgumentError('Unsupported recording sample rate.');
    }
    return await sendCommandWithStatusAck(
      BleConstants.cmdSampleRate(sampleRateHz),
    );
  }

  /// Apply the complete ARU configuration in one BLE command.
  Future<AruBleStatus> setCompleteConfiguration(
    Map<String, dynamic> configuration,
  ) async {
    if (!isConnected) {
      throw StateError('ARU BLE is not connected.');
    }

    final payload = <String, dynamic>{
      'cmd': 'SET_CONFIG',
      'config': configuration,
    };
    if (_nusClient != null) {
      await _nusClient!.sendJson(payload);
      await Future.delayed(const Duration(milliseconds: 300));
      try {
        final status = await _nusClient!.getStatus();
        _applyStatus(status);
        return status;
      } on TimeoutException {
        return _latestBleStatus ??
            AruBleStatus.parse('id=${_connected?.id ?? 'ARU'}');
      }
    }

    await writeCommand(jsonEncode(payload));
    return await sendCommandWithStatusAck(BleConstants.cmdGet);
  }

  /// Configure playback parameters.
  Future<void> setPlaybackConfig({
    required bool enabled,
    required int durationSec,
    required int repetitions,
    required int volume,
  }) async {
    if (durationSec < 0 || durationSec > 3600) {
      throw ArgumentError('Duration must be 0–3600 s.');
    }
    if (repetitions < 0 || repetitions > 10) {
      throw ArgumentError('Repetitions must be 0–10.');
    }
    if (volume < 0 || volume > 100) {
      throw ArgumentError('Volume must be 0–100.');
    }

    await writeCommand(BleConstants.cmdPlayEnabled(enabled));
    await Future.delayed(const Duration(milliseconds: 150));
    await writeCommand(BleConstants.cmdPlaySec(durationSec));
    await Future.delayed(const Duration(milliseconds: 150));
    await writeCommand(BleConstants.cmdPlayRep(repetitions));
    await Future.delayed(const Duration(milliseconds: 150));
    await sendCommandWithStatusAck(BleConstants.cmdPlayVol(volume));
  }

  Future<void> setPlaybackEnabled(bool enabled) async {
    await sendCommandWithStatusAck(BleConstants.cmdPlayEnabled(enabled));
  }

  Future<void> setPlaybackDuration(int seconds) async {
    if (seconds < 0 || seconds > 3600) {
      throw ArgumentError('Duration must be 0–3600 s.');
    }
    await sendCommandWithStatusAck(BleConstants.cmdPlaySec(seconds));
  }

  Future<void> setPlaybackRepetitions(int repetitions) async {
    if (repetitions < 0 || repetitions > 10) {
      throw ArgumentError('Repetitions must be 0–10.');
    }
    await sendCommandWithStatusAck(BleConstants.cmdPlayRep(repetitions));
  }

  Future<void> setPlaybackVolume(int volume) async {
    if (volume < 0 || volume > 100) {
      throw ArgumentError('Volume must be 0–100.');
    }
    await sendCommandWithStatusAck(BleConstants.cmdPlayVol(volume));
  }

  /// Configure a duty cycle window (D1, D2, or D3).
  Future<AruBleStatus> setDutyWindow({
    required String windowId, // D1, D2, D3
    required bool enabled,
    required int startHour,
    required int startMinute,
    required int endHour,
    required int endMinute,
  }) async {
    if (startHour < 0 || startHour > 23 || endHour < 0 || endHour > 23) {
      throw ArgumentError('Hour must be 0–23.');
    }
    if (startMinute < 0 ||
        startMinute > 59 ||
        endMinute < 0 ||
        endMinute > 59) {
      throw ArgumentError('Minute must be 0–59.');
    }
    final cmd = BleConstants.cmdDutyWindow(
      windowId,
      enabled,
      startHour,
      startMinute,
      endHour,
      endMinute,
    );
    return await sendCommandWithStatusAck(cmd);
  }

  /// Writes every editable NVS value, then requests one confirming snapshot.
  Future<AruBleStatus> applyNvsConfiguration({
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
    if (_nusClient != null) {
      final configPayload = <String, dynamic>{
        'recordSec': recordSeconds,
        'sampleRateHz': sampleRateHz,
        'filterEnabled': filterEnabled,
        'filterHighPassHz': filterEnabled ? filterHighPassHz : 0,
        'filterLowPassHz': filterEnabled ? filterLowPassHz : 0,
        'playEnabled': playbackEnabled,
        'playSec': playbackSeconds,
        'playRep': playbackRepetitions,
        'playVol': playbackVolume,
        for (final entry in dutyWindows.entries) entry.key: entry.value,
      };
      final configVersion = await _nusClient!.setConfig(configPayload);
      final parsedDuty = <String, AruDutyWindow>{};
      dutyWindows.forEach((key, val) {
        parsedDuty[key] = AruDutyWindow(
          enabled: val['enabled'] == true,
          startHour: (val['startHour'] as num?)?.toInt() ?? 0,
          startMinute: (val['startMinute'] as num?)?.toInt() ?? 0,
          endHour: (val['endHour'] as num?)?.toInt() ?? 0,
          endMinute: (val['endMinute'] as num?)?.toInt() ?? 0,
        );
      });
      final updated =
          (_latestBleStatus ??
                  AruBleStatus.parse('id=${_connected?.id ?? 'ARU'}'))
              .copyWith(
                recordSec: recordSeconds,
                sampleRateHz: sampleRateHz,
                filterEnabled: filterEnabled,
                filterHighPassHz: filterEnabled ? filterHighPassHz : 0,
                filterLowPassHz: filterEnabled ? filterLowPassHz : 0,
                filterGain: _latestBleStatus?.filterGain,
                playEnabled: playbackEnabled,
                playSec: playbackSeconds,
                playRep: playbackRepetitions,
                playVol: playbackVolume,
                dutyWindows: parsedDuty,
                configVersion: configVersion ?? _latestBleStatus?.configVersion,
                lastSyncedAt: DateTime.now(),
              );
      _applyStatus(updated);
      return updated;
    }

    return await setCompleteConfiguration({
      'recordSec': recordSeconds,
      'sampleRateHz': sampleRateHz,
      'filterEnabled': filterEnabled,
      'filterHighPassHz': filterEnabled ? filterHighPassHz : 0,
      'filterLowPassHz': filterEnabled ? filterLowPassHz : 0,
      'playEnabled': playbackEnabled,
      'playSec': playbackSeconds,
      'playRep': playbackRepetitions,
      'playVol': playbackVolume,
      'dutyWindows': dutyWindows,
    });
  }

  /// Request a status refresh (`GET`).
  Future<AruBleStatus> requestStatus() async {
    if (_nusClient != null) {
      final status = await _nusClient!.getStatus();
      _applyStatus(status);
      return status;
    }
    return await sendCommandWithStatusAck(BleConstants.cmdGet);
  }

  /// Ask the ARU to acquire GPS only when the user explicitly requests it.
  Future<AruBleStatus> fetchGps() async {
    if (!isConnected) {
      throw StateError('ARU BLE is not connected.');
    }

    await writeCommand(BleConstants.cmdFetchGps);
    if (_nusClient != null) {
      await Future.delayed(const Duration(milliseconds: 300));
      final status = await _nusClient!.getStatus();
      _applyStatus(status);
      return status;
    }
    return await sendCommandWithStatusAck(BleConstants.cmdGet);
  }

  void _applyStatus(AruBleStatus parsed) {
    _latestBleStatus = parsed;
    _bleStatusController.add(parsed);
    if (_connected != null) {
      _connected = _connected!.copyWith(
        status: _connected!.status.copyWith(
          batteryPercent: parsed.batteryPercent,
          storagePercent: parsed.sdFreePercent != null
              ? (100 - parsed.sdFreePercent!)
              : null,
          firmwareVersion:
              parsed.firmwareVersion ?? _connected!.status.firmwareVersion,
          gpsActive:
              parsed.gpsActive ??
              (parsed.latitude != null && parsed.longitude != null),
          latitude: parsed.latitude,
          longitude: parsed.longitude,
          lastSync: DateTime.now(),
          hasTelemetry: true,
        ),
      );
      _connectedDeviceController.add(_connected);
    }
  }

  void _cleanupConnection() {
    _statusNotificationSubscription?.cancel();
    _statusNotificationSubscription = null;
    _connectionStateSubscription?.cancel();
    _connectionStateSubscription = null;
    _commandChar = null;
    _statusChar = null;
    _deviceInfoChar = null;
    _nusRxChar = null;
    _nusTxChar = null;
    _nusClient?.dispose();
    _nusClient = null;
    _latestBleStatus = null;
    _bleStatusController.add(null);
    _deviceInfoString = null;
    _device = null;
    _connected = null;
    _connectedDeviceController.add(null);
  }

  void _listenForConnectionState(BluetoothDevice device) {
    _connectionStateSubscription?.cancel();
    _connectionStateSubscription = device.connectionState.listen(
      (state) {
        if (state != BluetoothConnectionState.disconnected) return;
        if (_device?.remoteId != device.remoteId) return;
        debugPrint('BLE: ARU disconnected (${device.remoteId.str})');
        _cleanupConnection();
      },
      onError: (Object error, StackTrace stackTrace) {
        if (_device?.remoteId != device.remoteId) return;
        debugPrint('BLE: connection state stream failed: $error');
        _cleanupConnection();
      },
    );
  }

  Future<void> disconnect() async {
    try {
      if (_nusClient != null) {
        await _nusClient!
            .sendJson({'cmd': 'DISCONNECT'})
            .timeout(const Duration(seconds: 2));
      }
    } catch (_) {}
    try {
      if (_device != null) {
        await _device!.disconnect();
      } else {
        for (final d in FlutterBluePlus.connectedDevices) {
          if (d.remoteId.str == _connected?.bleRemoteId ||
              d.platformName == _connected?.id) {
            await d.disconnect();
          }
        }
      }
    } catch (_) {}
    _cleanupConnection();
  }

  // Legacy stubs kept for backwards compatibility with repository
  Future<DeviceStatus> readStatus() async {
    if (_connected == null) return DeviceStatus.offline();
    return _connected!.status;
  }

  Future<void> setRecording(bool enabled) async {}
  Future<void> sendCommand(int command) async {}
  Future<RecordingSchedule> readSchedule() async =>
      RecordingSchedule.defaultSchedule;
  Future<void> writeSchedule(RecordingSchedule schedule) async {}
  Future<void> writeWifiCredentials({
    required String ssid,
    required String password,
  }) async {}

  void dispose() {
    _scanSubscription?.cancel();
    _connectionStateSubscription?.cancel();
    _statusNotificationSubscription?.cancel();
    _scanResultsController.close();
    _isScanningController.close();
    _connectedDeviceController.close();
    _bleStatusController.close();
  }
}
