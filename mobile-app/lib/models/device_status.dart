import 'operating_state.dart';

/// Telemetry snapshot for a single ARU.
///
/// Every field other than the core five is optional: the current firmware
/// and Base Station uplink do not report all of them yet, and the UI is
/// required to show "—" instead of inventing values.
class DeviceStatus {
  const DeviceStatus({
    required this.isOnline,
    this.batteryPercent,
    this.batteryVoltageMv,
    this.storagePercent,
    this.gpsActive = false,
    this.gpsFixValid,
    this.gpsCoordinateAgeSec,
    this.isRecording = false,
    this.operatingState = OperatingState.unknown,
    this.lastSync,
    this.lastHeartbeat,
    this.lastCommunication,
    this.rtcTimestampMs,
    this.latitude,
    this.longitude,
    this.firmwareVersion,
    this.signalStrength,
    this.storageTotalBytes,
    this.storageUsedBytes,
    this.sdCardMounted = false,
    this.hardwareErrorFlags,
    this.configVersion,
    this.hasTelemetry = false,
    this.currentConfiguration,
  });

  final bool isOnline;
  final int? batteryPercent;
  final int? batteryVoltageMv;
  final int? storagePercent;
  final bool gpsActive;
  final bool? gpsFixValid;
  final int? gpsCoordinateAgeSec;
  final bool isRecording;
  final OperatingState operatingState;

  final DateTime? lastSync;
  final DateTime? lastHeartbeat;

  /// Merged "last communication" timestamp from whichever source reported it.
  final DateTime? lastCommunication;
  final int? rtcTimestampMs;

  final double? latitude;
  final double? longitude;
  final String? firmwareVersion;
  final int? signalStrength;

  final int? storageTotalBytes;
  final int? storageUsedBytes;
  final bool sdCardMounted;
  final int? hardwareErrorFlags;
  final int? configVersion;

  /// False when the device is reachable but reports no telemetry yet, so the
  /// UI shows "—" instead of a fabricated battery or storage figure.
  final bool hasTelemetry;
  final Map<String, dynamic>? currentConfiguration;

  /// Best-effort last-seen timestamp used by list rows and headers.
  DateTime? get lastSeen => lastCommunication ?? lastHeartbeat ?? lastSync;

  /// Remaining SD capacity, when the firmware reports both values.
  int? get storageFreeBytes {
    final total = storageTotalBytes;
    final used = storageUsedBytes;
    if (total == null) return null;
    return (total - (used ?? 0)).clamp(0, total);
  }

  bool get hasLocation =>
      latitude != null &&
      longitude != null &&
      latitude != 0.0 &&
      longitude != 0.0;

  DeviceStatus copyWith({
    bool? isOnline,
    int? batteryPercent,
    int? batteryVoltageMv,
    int? storagePercent,
    bool? gpsActive,
    bool? isRecording,
    OperatingState? operatingState,
    DateTime? lastSync,
    DateTime? lastHeartbeat,
    DateTime? lastCommunication,
    double? latitude,
    double? longitude,
    String? firmwareVersion,
    int? configVersion,
    int? signalStrength,
    int? storageTotalBytes,
    int? storageUsedBytes,
    bool? sdCardMounted,
    bool? hasTelemetry,
    Map<String, dynamic>? currentConfiguration,
  }) {
    return DeviceStatus(
      isOnline: isOnline ?? this.isOnline,
      batteryPercent: batteryPercent ?? this.batteryPercent,
      batteryVoltageMv: batteryVoltageMv ?? this.batteryVoltageMv,
      storagePercent: storagePercent ?? this.storagePercent,
      gpsActive: gpsActive ?? this.gpsActive,
      isRecording: isRecording ?? this.isRecording,
      operatingState: operatingState ?? this.operatingState,
      lastSync: lastSync ?? this.lastSync,
      lastHeartbeat: lastHeartbeat ?? this.lastHeartbeat,
      lastCommunication: lastCommunication ?? this.lastCommunication,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      configVersion: configVersion ?? this.configVersion,
      signalStrength: signalStrength ?? this.signalStrength,
      storageTotalBytes: storageTotalBytes ?? this.storageTotalBytes,
      storageUsedBytes: storageUsedBytes ?? this.storageUsedBytes,
      sdCardMounted: sdCardMounted ?? this.sdCardMounted,
      hasTelemetry: hasTelemetry ?? this.hasTelemetry,
      currentConfiguration: currentConfiguration ?? this.currentConfiguration,
    );
  }

  /// Reachable over BLE, but the firmware exposes no status characteristic.
  static DeviceStatus linkOnly() => const DeviceStatus(
    isOnline: true,
    batteryPercent: null,
    storagePercent: null,
    gpsActive: false,
    isRecording: false,
    operatingState: OperatingState.unknown,
    hasTelemetry: false,
    currentConfiguration: null,
  );

  static DeviceStatus offline() => const DeviceStatus(
    isOnline: false,
    batteryPercent: null,
    storagePercent: null,
    gpsActive: false,
    isRecording: false,
    operatingState: OperatingState.offline,
    hasTelemetry: false,
    currentConfiguration: null,
  );
}
