/// GATT UUIDs for the custom ARU firmware.
///
/// Share this file with your hardware team so app and firmware stay aligned.
/// Replace placeholder UUIDs with your final values when firmware is ready.
class BleConstants {
  static const aruServiceUuid = '0000ARU0-0000-1000-8000-00805F9B34FB';

  static const statusCharacteristicUuid =
      '0000ARU1-0000-1000-8000-00805F9B34FB';
  static const batteryCharacteristicUuid =
      '0000ARU2-0000-1000-8000-00805F9B34FB';
  static const storageCharacteristicUuid =
      '0000ARU3-0000-1000-8000-00805F9B34FB';
  static const gpsCharacteristicUuid = '0000ARU4-0000-1000-8000-00805F9B34FB';
  static const recordingControlUuid = '0000ARU5-0000-1000-8000-00805F9B34FB';
  static const configCharacteristicUuid =
      '0000ARU6-0000-1000-8000-00805F9B34FB';
  static const commandCharacteristicUuid =
      '0000ARU7-0000-1000-8000-00805F9B34FB';

  /// Devices advertising this name prefix are treated as ARUs.
  static const deviceNamePrefix = 'ARU';

  /// Recording control values written to [recordingControlUuid].
  static const recordStart = 0x01;
  static const recordStop = 0x00;

  /// Remote commands written to [commandCharacteristicUuid].
  static const commandReboot = 0x01;
  static const commandSync = 0x02;
}
