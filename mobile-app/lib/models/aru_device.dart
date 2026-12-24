import 'aru_ble_status.dart';
import 'connection_source.dart';
import 'device_status.dart';

class AruConfigurationCommand {
  const AruConfigurationCommand({
    required this.commandId,
    required this.transport,
    required this.status,
    required this.requestedAt,
    required this.updatedAt,
    required this.configuration,
    this.baseStationId,
    this.message,
    this.configVersion,
  });

  final String commandId;
  final String transport;
  final String status;
  final int requestedAt;
  final int updatedAt;
  final Map<String, dynamic> configuration;
  final String? baseStationId;
  final String? message;
  final int? configVersion;

  factory AruConfigurationCommand.fromJson(
    String commandId,
    Map<dynamic, dynamic> json,
  ) {
    final rawConfiguration = json['configuration'];
    final configuration = rawConfiguration is Map
        ? rawConfiguration.map((key, value) => MapEntry(key.toString(), value))
        : <String, dynamic>{};
    int asInt(dynamic value) => value is num
        ? value.toInt()
        : int.tryParse(value?.toString() ?? '') ?? 0;
    final createdAt = asInt(json['createdAt'] ?? json['requestedAt']);

    return AruConfigurationCommand(
      commandId: commandId,
      transport: json['transport']?.toString() ?? 'unknown',
      status: json['status']?.toString().toLowerCase() ?? 'unknown',
      requestedAt: createdAt,
      updatedAt: asInt(json['updatedAt'] ?? createdAt),
      configuration: configuration,
      baseStationId: json['baseStationId']?.toString(),
      message: json['message']?.toString(),
      configVersion: json['configVersion'] == null
          ? null
          : asInt(json['configVersion']),
    );
  }

  Map<String, dynamic> toJson() => {
    'transport': transport,
    'status': status,
    'createdAt': requestedAt,
    'updatedAt': updatedAt,
    'configuration': configuration,
    if (baseStationId != null) 'baseStationId': baseStationId,
    if (message != null) 'message': message,
    if (configVersion != null) 'configVersion': configVersion,
  };
}

/// A registered Autonomous Recording Unit.
///
/// For registered ARUs, [id] is the researcher-assigned ARU ID and [name] is
/// its visible display name. [hardwareUid] identifies the physical unit.
/// [baseStationId] enforces the "one ARU belongs to one Base Station at a time" rule.
class AruDevice {
  const AruDevice({
    required this.id,
    required this.name,
    required this.status,
    this.hardwareUid,
    this.loraAddress,
    this.networkId,
    this.organizationId,
    this.localBleStatus,
    this.serialNumber,
    this.bleRemoteId,
    this.connectionSource = ConnectionSource.none,
    this.baseStationId,
    this.baseStationName,
    this.baseHardwareUid,
    this.baseLoraAddress,
    this.assignmentStatus,
    this.registeredAt,
    this.firmwareVersion,
    this.isDemo = false,
    this.lastConfiguration,
    this.lastConfigurationAt,
    this.configurationCommands = const [],
  });

  final String id;
  final String name;
  final String? hardwareUid;
  final int? loraAddress;
  final String? networkId;
  final String? organizationId;

  /// Cloud-reported telemetry from Firebase (through Base station or direct).
  final DeviceStatus status;

  /// Local BLE-reported status when connected to the ARU locally.
  /// Kept separate so stale local readings do not overwrite cloud data.
  final AruBleStatus? localBleStatus;

  final String? serialNumber;
  final String? bleRemoteId;
  final ConnectionSource connectionSource;

  /// Base Station this ARU is currently assigned to.
  final String? baseStationId;
  final String? baseStationName;
  final String? baseHardwareUid;
  final int? baseLoraAddress;
  final String? assignmentStatus; // 'pending', 'synced', 'failed'

  final DateTime? registeredAt;
  final String? firmwareVersion;

  /// True when the record comes from the bundled demo dataset rather than a
  /// live Firebase/BLE source.
  final bool isDemo;
  final Map<String, dynamic>? lastConfiguration;
  final DateTime? lastConfigurationAt;
  final List<AruConfigurationCommand> configurationCommands;

  bool get isBleConnected =>
      connectionSource == ConnectionSource.ble ||
      connectionSource == ConnectionSource.bleAndCloud;

  bool get isCloudConnected =>
      connectionSource == ConnectionSource.cloud ||
      connectionSource == ConnectionSource.bleAndCloud;

  bool get isOnline => status.isOnline;

  bool get isAssignedToBaseStation => baseStationId != null;

  bool get hasLowBattery =>
      status.isOnline &&
      status.batteryPercent != null &&
      status.batteryPercent! <= 20;

  /// A storage warning is raised when the SD card is under 10% free or the
  /// card is not mounted.
  bool get hasStorageWarning =>
      status.isOnline &&
      (!status.sdCardMounted ||
          (status.storagePercent != null && status.storagePercent! >= 90));

  AruDevice copyWith({
    String? id,
    String? name,
    String? hardwareUid,
    int? loraAddress,
    String? networkId,
    String? organizationId,
    DeviceStatus? status,
    AruBleStatus? localBleStatus,
    bool clearLocalBleStatus = false,
    String? serialNumber,
    String? bleRemoteId,
    ConnectionSource? connectionSource,
    String? baseStationId,
    bool clearBaseStation = false,
    bool clearLoraAssignment = false,
    String? baseStationName,
    String? baseHardwareUid,
    int? baseLoraAddress,
    String? assignmentStatus,
    DateTime? registeredAt,
    String? firmwareVersion,
    bool? isDemo,
    Map<String, dynamic>? lastConfiguration,
    DateTime? lastConfigurationAt,
    List<AruConfigurationCommand>? configurationCommands,
  }) {
    return AruDevice(
      id: id ?? this.id,
      name: name ?? this.name,
      hardwareUid: hardwareUid ?? this.hardwareUid,
      loraAddress: clearLoraAssignment
          ? null
          : (loraAddress ?? this.loraAddress),
      networkId: clearLoraAssignment ? null : (networkId ?? this.networkId),
      organizationId: organizationId ?? this.organizationId,
      status: status ?? this.status,
      localBleStatus: clearLocalBleStatus
          ? null
          : (localBleStatus ?? this.localBleStatus),
      serialNumber: serialNumber ?? this.serialNumber,
      bleRemoteId: bleRemoteId ?? this.bleRemoteId,
      connectionSource: connectionSource ?? this.connectionSource,
      baseStationId: clearBaseStation || clearLoraAssignment
          ? null
          : (baseStationId ?? this.baseStationId),
      baseStationName: clearBaseStation || clearLoraAssignment
          ? null
          : (baseStationName ?? this.baseStationName),
      baseHardwareUid: clearBaseStation || clearLoraAssignment
          ? null
          : (baseHardwareUid ?? this.baseHardwareUid),
      baseLoraAddress: clearBaseStation || clearLoraAssignment
          ? null
          : (baseLoraAddress ?? this.baseLoraAddress),
      assignmentStatus:
          assignmentStatus ??
          (clearBaseStation || clearLoraAssignment
              ? null
              : this.assignmentStatus),
      registeredAt: registeredAt ?? this.registeredAt,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      isDemo: isDemo ?? this.isDemo,
      lastConfiguration: lastConfiguration ?? this.lastConfiguration,
      lastConfigurationAt: lastConfigurationAt ?? this.lastConfigurationAt,
      configurationCommands:
          configurationCommands ?? this.configurationCommands,
    );
  }

  /// Detach the ARU from its Base Station without touching other fields.
  AruDevice withoutBaseStation() {
    return AruDevice(
      id: id,
      name: name,
      hardwareUid: hardwareUid,
      loraAddress: loraAddress,
      networkId: networkId,
      organizationId: organizationId,
      status: status,
      serialNumber: serialNumber,
      bleRemoteId: bleRemoteId,
      connectionSource: connectionSource,
      registeredAt: registeredAt,
      firmwareVersion: firmwareVersion,
      isDemo: isDemo,
      configurationCommands: configurationCommands,
    );
  }
}
