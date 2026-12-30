import '../../core/config/app_config.dart';
import '../../models/aru_device.dart';
import '../../models/connection_source.dart';
import '../../models/device_status.dart';
import '../../models/recording_schedule.dart';
import 'api/api_service.dart';
import 'ble/ble_service.dart';
import 'ble/mock_ble_service.dart';
import 'ble/real_ble_service.dart';

class DeviceRepository {
  DeviceRepository({
    BleService? bleService,
    ApiService? apiService,
  })  : _ble = bleService ??
      (AppConfig.useMockBle ? MockBleService() : RealBleService()),
        _api = apiService ?? const ApiService();

  final BleService _ble;
  final ApiService _api;

  Stream<List<BleScanResult>> get scanResults => _ble.scanResults;
  Stream<bool> get isScanning => _ble.isScanning;
  Stream<AruDevice?> get bleConnectedDevice => _ble.connectedDevice;

  Future<List<AruDevice>> loadAllDevices() async {
    final cloudDevices = await _api.fetchDevices();

    AruDevice? bleDevice;
    try {
      bleDevice = await _ble.connectedDevice.first.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () => null,
      );
    } catch (_) {
      bleDevice = null;
    }

    if (bleDevice == null) {
      return cloudDevices;
    }

    final connectedBleDevice = bleDevice;

    final merged = <String, AruDevice>{};
    for (final device in cloudDevices) {
      merged[device.id] = device;
    }

    merged[connectedBleDevice.id] = connectedBleDevice.copyWith(
      connectionSource: cloudDevices.any((d) => d.id == connectedBleDevice.id)
          ? ConnectionSource.bleAndCloud
          : ConnectionSource.ble,
    );

    return merged.values.toList();
  }

  Future<void> startBleScan() => _ble.startScan();
  Future<void> stopBleScan() => _ble.stopScan();
  Future<AruDevice> connectBle(String remoteId) => _ble.connect(remoteId);
  Future<void> disconnectBle() => _ble.disconnect();
  Future<DeviceStatus> refreshBleStatus() => _ble.readStatus();
  Future<void> setRecording(bool enabled) => _ble.setRecording(enabled);
  Future<void> sendBleCommand(int command) => _ble.sendCommand(command);
  Future<RecordingSchedule> readSchedule() => _ble.readSchedule();
  Future<void> writeSchedule(RecordingSchedule schedule) =>
      _ble.writeSchedule(schedule);

  Future<void> writeWifiCredentials({
    required String ssid,
    required String password,
  }) =>
      _ble.writeWifiCredentials(ssid: ssid, password: password);

  void dispose() => _ble.dispose();
}