import 'connection_source.dart';
import 'device_status.dart';

class AruDevice {
  const AruDevice({
    required this.id,
    required this.name,
    required this.status,
    this.serialNumber,
    this.bleRemoteId,
    this.connectionSource = ConnectionSource.none,
  });

  final String id;
  final String name;
  final DeviceStatus status;
  final String? serialNumber;
  final String? bleRemoteId;
  final ConnectionSource connectionSource;

  bool get isBleConnected => connectionSource == ConnectionSource.ble ||
      connectionSource == ConnectionSource.bleAndCloud;

  AruDevice copyWith({
    String? id,
    String? name,
    DeviceStatus? status,
    String? serialNumber,
    String? bleRemoteId,
    ConnectionSource? connectionSource,
  }) {
    return AruDevice(
      id: id ?? this.id,
      name: name ?? this.name,
      status: status ?? this.status,
      serialNumber: serialNumber ?? this.serialNumber,
      bleRemoteId: bleRemoteId ?? this.bleRemoteId,
      connectionSource: connectionSource ?? this.connectionSource,
    );
  }
}
