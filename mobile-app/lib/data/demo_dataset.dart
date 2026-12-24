import '../models/aru_device.dart';
import '../models/base_station.dart';
import '../models/connection_source.dart';
import '../models/device_status.dart';

/// Bundled seed dataset representing field deployed ARUs and Base Stations.
///
/// Clearly marked as demo devices so operators know which are live telemetry
/// versus seeded baseline demonstration data.
class DemoDataset {
  const DemoDataset._();

  static List<BaseStation> baseStations() {
    final now = DateTime.now();
    return [
      BaseStation(
        id: 'BS-01',
        name: 'North Ridge Gateway',
        location: 'Sinharaja North Ridge · Tower 1',
        isOnline: true,
        connectedAruCount: 3,
        totalAruCount: 4,
        lastCommunication: now.subtract(const Duration(minutes: 4)),
        firmwareVersion: 'v1.4.2-gw',
        signalStrength: -68,
        isDemo: true,
      ),
      BaseStation(
        id: 'BS-02',
        name: 'Wetland Station',
        location: 'Kanneliya Stream Basin · Post 3',
        isOnline: true,
        connectedAruCount: 1,
        totalAruCount: 1,
        lastCommunication: now.subtract(const Duration(minutes: 12)),
        firmwareVersion: 'v1.4.0-gw',
        signalStrength: -74,
        isDemo: true,
      ),
      BaseStation(
        id: 'BS-03',
        name: 'Cloud Forest Relay',
        location: 'Peak Canopy Station · Sector C',
        isOnline: false,
        connectedAruCount: 0,
        totalAruCount: 1,
        lastCommunication: now.subtract(const Duration(hours: 19)),
        firmwareVersion: 'v1.3.9-gw',
        signalStrength: -92,
        isDemo: true,
      ),
    ];
  }

  static List<AruDevice> devices() {
    final now = DateTime.now();
    return [
      AruDevice(
        id: 'ARU001',
        name: 'North Ridge · Canopy A',
        serialNumber: 'ARU-2026-001',
        baseStationId: 'BS-01',
        baseStationName: 'North Ridge Gateway',
        connectionSource: ConnectionSource.cloud,
        registeredAt: now.subtract(const Duration(days: 45)),
        firmwareVersion: 'v2.1.0-proto',
        isDemo: true,
        status: DeviceStatus(
          isOnline: true,
          batteryPercent: 88,
          storagePercent: 46,
          gpsActive: true,
          isRecording: false,
          lastSync: now.subtract(const Duration(minutes: 4)),
          lastHeartbeat: now.subtract(const Duration(minutes: 4)),
          latitude: 6.4125,
          longitude: 80.4589,
          signalStrength: -72,
          firmwareVersion: 'v2.1.0-proto',
        ),
      ),
      AruDevice(
        id: 'ARU002',
        name: 'North Ridge · Ridge B',
        serialNumber: 'ARU-2026-002',
        baseStationId: 'BS-01',
        baseStationName: 'North Ridge Gateway',
        connectionSource: ConnectionSource.cloud,
        registeredAt: now.subtract(const Duration(days: 30)),
        firmwareVersion: 'v2.0.4',
        isDemo: true,
        status: DeviceStatus(
          isOnline: true,
          batteryPercent: 18,
          storagePercent: 78,
          gpsActive: true,
          isRecording: false,
          lastSync: now.subtract(const Duration(minutes: 26)),
          lastHeartbeat: now.subtract(const Duration(minutes: 26)),
          latitude: 6.4150,
          longitude: 80.4610,
          signalStrength: -84,
          firmwareVersion: 'v2.0.4',
        ),
      ),
      AruDevice(
        id: 'ARU003',
        name: 'Wetland · Hide 2 Pole',
        serialNumber: 'ARU-2026-003',
        baseStationId: 'BS-02',
        baseStationName: 'Wetland Station',
        connectionSource: ConnectionSource.cloud,
        registeredAt: now.subtract(const Duration(days: 20)),
        firmwareVersion: 'v2.1.0-proto',
        isDemo: true,
        status: DeviceStatus(
          isOnline: true,
          batteryPercent: 95,
          storagePercent: 32,
          gpsActive: false,
          isRecording: true,
          lastSync: now.subtract(const Duration(minutes: 12)),
          lastHeartbeat: now.subtract(const Duration(minutes: 12)),
          latitude: 6.2541,
          longitude: 80.3392,
          signalStrength: -65,
          firmwareVersion: 'v2.1.0-proto',
        ),
      ),
      AruDevice(
        id: 'ARU004',
        name: 'North Ridge · Stream Edge',
        serialNumber: 'ARU-2026-004',
        baseStationId: 'BS-01',
        baseStationName: 'North Ridge Gateway',
        connectionSource: ConnectionSource.cloud,
        registeredAt: now.subtract(const Duration(days: 15)),
        firmwareVersion: 'v2.0.0',
        isDemo: true,
        status: DeviceStatus(
          isOnline: false,
          batteryPercent: 42,
          storagePercent: 61,
          gpsActive: false,
          isRecording: false,
          lastSync: now.subtract(const Duration(hours: 9)),
          lastHeartbeat: now.subtract(const Duration(hours: 9)),
          latitude: 6.4098,
          longitude: 80.4552,
          signalStrength: -95,
          firmwareVersion: 'v2.0.0',
        ),
      ),
      AruDevice(
        id: 'ARU005',
        name: 'Cloud Forest · Ridge B',
        serialNumber: 'ARU-2026-005',
        baseStationId: 'BS-03',
        baseStationName: 'Cloud Forest Relay',
        connectionSource: ConnectionSource.cloud,
        registeredAt: now.subtract(const Duration(days: 10)),
        firmwareVersion: 'v1.9.8',
        isDemo: true,
        status: DeviceStatus(
          isOnline: false,
          batteryPercent: 5,
          storagePercent: 91,
          gpsActive: false,
          isRecording: false,
          lastSync: now.subtract(const Duration(hours: 19)),
          lastHeartbeat: now.subtract(const Duration(hours: 19)),
          latitude: 6.4210,
          longitude: 80.4720,
          signalStrength: -99,
          firmwareVersion: 'v1.9.8',
        ),
      ),
    ];
  }
}
