import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:bird_monitoring_app/models/aru_ble_status.dart';
import 'package:bird_monitoring_app/models/aru_device.dart';
import 'package:bird_monitoring_app/models/connection_source.dart';
import 'package:bird_monitoring_app/models/device_status.dart';
import 'package:bird_monitoring_app/providers/device_provider.dart';
import 'package:bird_monitoring_app/services/ble/ble_service.dart';
import 'package:bird_monitoring_app/services/device_repository.dart';

void main() {
  test('disconnect clears BLE state but preserves the cloud ARU', () async {
    final cloudDevice = AruDevice(
      id: 'ARU-17',
      name: 'North Ridge',
      organizationId: 'org-1',
      registeredAt: DateTime.utc(2025),
      connectionSource: ConnectionSource.cloud,
      status: const DeviceStatus(isOnline: true, batteryPercent: 64),
    );
    final repository = _DisconnectTestRepository(cloudDevice);
    final provider = DeviceProvider(repository: repository);
    addTearDown(provider.dispose);

    provider.setOrganization('org-1');
    await Future<void>.delayed(Duration.zero);
    repository.emitConnected(
      cloudDevice.copyWith(
        connectionSource: ConnectionSource.ble,
        status: const DeviceStatus(isOnline: false, batteryPercent: 31),
        localBleStatus: const AruBleStatus(id: 'ARU-17', batteryPercent: 31),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(provider.selectedDevice?.isBleConnected, isTrue);
    expect(provider.selectedDevice?.isCloudConnected, isTrue);
    expect(provider.selectedDevice?.status.batteryPercent, 64);
    expect(provider.devices, hasLength(1));

    await provider.disconnectBle();

    final disconnected = provider.devices.single;
    expect(disconnected.id, cloudDevice.id);
    expect(disconnected.isBleConnected, isFalse);
    expect(disconnected.isCloudConnected, isTrue);
    expect(disconnected.localBleStatus, isNull);
    expect(disconnected.status.batteryPercent, 64);
    expect(provider.selectedDevice?.isBleConnected, isFalse);
    expect(provider.selectedDevice?.isCloudConnected, isTrue);
    expect(repository.isBleConnected, isFalse);
  });

  test(
    'unexpected BLE stream disconnect also updates the selected ARU',
    () async {
      final cloudDevice = AruDevice(
        id: 'ARU-18',
        name: 'South Ridge',
        organizationId: 'org-1',
        registeredAt: DateTime.utc(2025),
        connectionSource: ConnectionSource.cloud,
        status: const DeviceStatus(isOnline: true, batteryPercent: 58),
      );
      final repository = _DisconnectTestRepository(cloudDevice);
      final provider = DeviceProvider(repository: repository);
      addTearDown(provider.dispose);

      provider.setOrganization('org-1');
      await Future<void>.delayed(Duration.zero);
      repository.emitConnected(
        cloudDevice.copyWith(
          connectionSource: ConnectionSource.ble,
          localBleStatus: const AruBleStatus(id: 'ARU-18', batteryPercent: 28),
        ),
      );
      await Future<void>.delayed(Duration.zero);

      repository.emitDisconnected();
      await Future<void>.delayed(Duration.zero);

      expect(provider.selectedDevice?.id, cloudDevice.id);
      expect(provider.selectedDevice?.isBleConnected, isFalse);
      expect(provider.selectedDevice?.isCloudConnected, isTrue);
      expect(provider.selectedDevice?.localBleStatus, isNull);
      expect(provider.selectedDevice?.status.batteryPercent, 58);
    },
  );
}

class _DisconnectTestRepository extends DeviceRepository {
  _DisconnectTestRepository(this.cloudDevice)
    : super(bleService: BleService(listenForScanResults: false));

  final AruDevice cloudDevice;
  final StreamController<AruDevice?> _connection =
      StreamController<AruDevice?>.broadcast();
  bool _isConnected = false;

  @override
  Stream<AruDevice?> get bleConnectedDevice => _connection.stream;

  @override
  Stream<List<BleScanResult>> get scanResults => const Stream.empty();

  @override
  Stream<bool> get isScanning => const Stream.empty();

  @override
  Stream<AruBleStatus?> get bleStatusStream => const Stream.empty();

  @override
  bool get isBleConnected => _isConnected;

  @override
  Stream<List<AruDevice>> streamOrganizationDevices(String orgId) =>
      const Stream.empty();

  @override
  Future<List<AruDevice>> loadOrganizationDevices(String orgId) async => [
    cloudDevice,
  ];

  void emitConnected(AruDevice device) {
    _isConnected = true;
    _connection.add(device);
  }

  void emitDisconnected() {
    _isConnected = false;
    _connection.add(null);
  }

  @override
  Future<void> disconnectBle() async {
    emitDisconnected();
  }

  @override
  void dispose() {
    _connection.close();
    super.dispose();
  }
}
