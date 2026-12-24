import '../../data/demo_config.dart';
import '../../models/duty_cycle_configuration.dart';

/// Service managing duty cycles for ARU devices.
class DutyCycleService {
  DutyCycleService();

  Future<DutyCycleConfiguration> getConfiguration(String aruId) async {
    return DemoConfig.dutyCycleConfiguration();
  }

  Future<void> saveConfiguration(String aruId, DutyCycleConfiguration config) async {
    // In actual implementation, converts to BLE packet or writes to Firebase RTDB
    await Future.delayed(const Duration(milliseconds: 300));
  }
}
