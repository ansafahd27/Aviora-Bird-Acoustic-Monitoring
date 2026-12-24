enum ConnectionSource {
  none,
  ble,
  cloud,
  bleAndCloud,
}

extension ConnectionSourceLabel on ConnectionSource {
  String get label => switch (this) {
        ConnectionSource.none => 'Offline',
        ConnectionSource.ble => 'BLE',
        ConnectionSource.cloud => 'Cloud',
        ConnectionSource.bleAndCloud => 'BLE + Cloud',
      };
}
