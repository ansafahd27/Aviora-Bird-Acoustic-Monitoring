class DeviceStatus {
  const DeviceStatus({
    required this.isOnline,
    required this.batteryPercent,
    required this.storagePercent,
    required this.gpsActive,
    required this.isRecording,
    this.lastSync,
    this.lastHeartbeat,
    this.latitude,
    this.longitude,
    this.firmwareVersion,
    this.signalStrength,
  });

  final bool isOnline;
  final int batteryPercent;
  final int storagePercent;
  final bool gpsActive;
  final bool isRecording;
  final DateTime? lastSync;
  final DateTime? lastHeartbeat;
  final double? latitude;
  final double? longitude;
  final String? firmwareVersion;
  final int? signalStrength;

  DeviceStatus copyWith({
    bool? isOnline,
    int? batteryPercent,
    int? storagePercent,
    bool? gpsActive,
    bool? isRecording,
    DateTime? lastSync,
    DateTime? lastHeartbeat,
    double? latitude,
    double? longitude,
    String? firmwareVersion,
    int? signalStrength,
  }) {
    return DeviceStatus(
      isOnline: isOnline ?? this.isOnline,
      batteryPercent: batteryPercent ?? this.batteryPercent,
      storagePercent: storagePercent ?? this.storagePercent,
      gpsActive: gpsActive ?? this.gpsActive,
      isRecording: isRecording ?? this.isRecording,
      lastSync: lastSync ?? this.lastSync,
      lastHeartbeat: lastHeartbeat ?? this.lastHeartbeat,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      signalStrength: signalStrength ?? this.signalStrength,
    );
  }

  static DeviceStatus offline() => const DeviceStatus(
        isOnline: false,
        batteryPercent: 0,
        storagePercent: 0,
        gpsActive: false,
        isRecording: false,
      );
}
