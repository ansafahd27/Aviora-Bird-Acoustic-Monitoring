/// A Base Station (LoRa / Wi-Fi gateway) that relays commands and telemetry
/// between the backend and the ARUs assigned to it.
class BaseStation {
  const BaseStation({
    required this.id,
    required this.name,
    required bool isOnline,
    this.hardwareUid,
    this.loraAddress,
    this.networkId,
    this.organizationId,
    this.location,
    this.latitude,
    this.longitude,
    this.connectedAruCount = 0,
    this.totalAruCount = 0,
    this.lastCommunication,
    this.lastSeenAt,
    this.requireFreshness = false,
    this.firmwareVersion,
    this.signalStrength,
    this.wifiConnected,
    this.firebaseConnected,
    this.loraActive,
    this.batteryPercent,
    this.sdCardMounted,
    this.sdFreePercent,
    this.isDemo = false,
  }) : _reportedOnline = isOnline;

  final String id;
  final String name;
  final bool _reportedOnline;
  final String? hardwareUid;
  final int? loraAddress;
  final String? networkId;
  final String? organizationId;
  final String? location;
  final double? latitude;
  final double? longitude;

  /// ARUs currently reachable through this gateway.
  final int connectedAruCount;

  /// ARUs assigned to this gateway in the registry.
  final int totalAruCount;

  final DateTime? lastCommunication;
  final DateTime? lastSeenAt;
  final bool requireFreshness;
  final String? firmwareVersion;
  final int? signalStrength;
  final bool? wifiConnected;
  final bool? firebaseConnected;
  final bool? loraActive;
  final int? batteryPercent;
  final bool? sdCardMounted;
  final int? sdFreePercent;
  final bool isDemo;

  bool get isOnline {
    if (!_reportedOnline) return false;
    if (!requireFreshness) return true;
    final seenAt = lastSeenAt;
    if (seenAt == null) return false;
    final age = DateTime.now().difference(seenAt).inMilliseconds;
    return age >= 0 && age < 90000;
  }

  bool get hasAssignments => totalAruCount > 0;
  bool get hasLocation =>
      latitude != null && longitude != null && latitude != 0 && longitude != 0;

  bool get hasUnreachableArus => totalAruCount > connectedAruCount;

  BaseStation copyWith({
    String? id,
    String? name,
    bool? isOnline,
    String? hardwareUid,
    int? loraAddress,
    String? networkId,
    String? organizationId,
    String? location,
    double? latitude,
    double? longitude,
    int? connectedAruCount,
    int? totalAruCount,
    DateTime? lastCommunication,
    DateTime? lastSeenAt,
    bool? requireFreshness,
    String? firmwareVersion,
    int? signalStrength,
    int? batteryPercent,
    bool? sdCardMounted,
    int? sdFreePercent,
    bool? isDemo,
  }) {
    return BaseStation(
      id: id ?? this.id,
      name: name ?? this.name,
      isOnline: isOnline ?? this.isOnline,
      hardwareUid: hardwareUid ?? this.hardwareUid,
      loraAddress: loraAddress ?? this.loraAddress,
      networkId: networkId ?? this.networkId,
      organizationId: organizationId ?? this.organizationId,
      location: location ?? this.location,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      connectedAruCount: connectedAruCount ?? this.connectedAruCount,
      totalAruCount: totalAruCount ?? this.totalAruCount,
      lastCommunication: lastCommunication ?? this.lastCommunication,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      requireFreshness: requireFreshness ?? this.requireFreshness,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      signalStrength: signalStrength ?? this.signalStrength,
      batteryPercent: batteryPercent ?? this.batteryPercent,
      sdCardMounted: sdCardMounted ?? this.sdCardMounted,
      sdFreePercent: sdFreePercent ?? this.sdFreePercent,
      isDemo: isDemo ?? this.isDemo,
    );
  }
}
