import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

class BlePermissions {
  static Future<bool> request() async {
    if (Platform.isAndroid) {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ].request();

      return statuses.values.every(
        (status) => status.isGranted || status.isLimited,
      );
    }

    if (Platform.isIOS) {
      final bluetooth = await Permission.bluetooth.request();
      final location = await Permission.locationWhenInUse.request();
      return bluetooth.isGranted && location.isGranted;
    }

    return true;
  }
}
