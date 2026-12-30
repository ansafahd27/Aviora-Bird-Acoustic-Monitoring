import '../../models/aru_device.dart';
import '../../models/device_status.dart';

/// Stub for your backend team's REST API.
///
/// When the API is ready, implement these methods with HTTP calls
/// (e.g. using the `http` or `dio` package) and wire them through
/// [DeviceRepository].
class ApiService {
  const ApiService();

  Future<List<AruDevice>> fetchDevices() async {
    // TODO(backend): GET ${AppConfig.apiBaseUrl}/devices
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return const [];
  }

  Future<DeviceStatus?> fetchDeviceStatus(String deviceId) async {
    // TODO(backend): GET ${AppConfig.apiBaseUrl}/devices/$deviceId/status
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return null;
  }

  Future<void> sendRemoteCommand(String deviceId, String command) async {
    // TODO(backend): POST ${AppConfig.apiBaseUrl}/devices/$deviceId/commands
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
}
