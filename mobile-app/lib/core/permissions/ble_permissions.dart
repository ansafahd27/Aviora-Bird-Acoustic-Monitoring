import 'dart:io';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

class BlePermissions {
  /// Requests necessary Bluetooth and Location permissions according to Android version
  /// and checks if Bluetooth hardware is enabled on the device.
  static Future<bool> request() async {
    if (Platform.isAndroid) {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ].request();

      // Check if Bluetooth is turned on
      try {
        final adapterState = await FlutterBluePlus.adapterState.first;
        if (adapterState != BluetoothAdapterState.on) {
          return false;
        }
      } catch (_) {}

      // On Android 12+ (API 31+), bluetoothScan & bluetoothConnect are sufficient.
      // Do not block scanning if location permission is denied unless required.
      final scanGranted = statuses[Permission.bluetoothScan]?.isGranted == true;
      final connectGranted = statuses[Permission.bluetoothConnect]?.isGranted == true;
      if (scanGranted && connectGranted) {
        return true;
      }

      final permissionsGranted = statuses.values.any(
        (status) => status.isGranted || status.isLimited,
      );

      return permissionsGranted;
    }

    if (Platform.isIOS) {
      final bluetooth = await Permission.bluetooth.request();
      final location = await Permission.locationWhenInUse.request();
      return bluetooth.isGranted && location.isGranted;
    }

    return true;
  }

  static Future<bool> isBluetoothTurnedOn() async {
    try {
      final adapterState = await FlutterBluePlus.adapterState.first;
      return adapterState == BluetoothAdapterState.on;
    } catch (_) {
      return true;
    }
  }
}
