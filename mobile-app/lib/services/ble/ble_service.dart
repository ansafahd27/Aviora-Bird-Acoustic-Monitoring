import '../../models/aru_device.dart';
import '../../models/device_status.dart';
import '../../models/recording_schedule.dart';

class BleScanResult {
  const BleScanResult({
    required this.remoteId,
    required this.name,
    required this.rssi,
  });

  final String remoteId;
  final String name;
  final int rssi;
}

abstract class BleService {
  Stream<List<BleScanResult>> get scanResults;
  Stream<bool> get isScanning;
  Stream<AruDevice?> get connectedDevice;

  Future<void> startScan({Duration timeout = const Duration(seconds: 10)});
  Future<void> stopScan();
  Future<AruDevice> connect(String remoteId);
  Future<void> disconnect();
  Future<DeviceStatus> readStatus();
  Future<void> setRecording(bool enabled);
  Future<void> sendCommand(int command);
  Future<RecordingSchedule> readSchedule();
  Future<void> writeSchedule(RecordingSchedule schedule);
  Future<void> writeWifiCredentials({required String ssid, required String password});
  void dispose();
}
