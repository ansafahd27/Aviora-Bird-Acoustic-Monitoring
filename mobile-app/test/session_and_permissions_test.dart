import 'package:flutter_test/flutter_test.dart';
import 'package:bird_monitoring_app/models/app_session_model.dart';
import 'package:bird_monitoring_app/models/base_station.dart';
import 'package:bird_monitoring_app/models/aru_device.dart';
import 'package:bird_monitoring_app/models/device_status.dart';
import 'package:bird_monitoring_app/models/lora_reservation.dart';
import 'package:bird_monitoring_app/core/permissions/app_permissions.dart';

void main() {
  group('Session & Permissions Test', () {
    test('Organization session has elevated permissions', () {
      const orgSession = AppSession(
        accountType: AccountType.organization,
        accountId: 'ORG001',
        organizationId: 'ORG001',
        displayName: 'Test Organization',
        email: 'org@test.com',
      );

      expect(orgSession.isOrganization, isTrue);
      expect(orgSession.isMember, isFalse);
      expect(AppPermissions.canChangeOrganizationPassword(orgSession), isTrue);
      expect(AppPermissions.canManageMembers(orgSession), isTrue);
      expect(AppPermissions.canEditOrganization(orgSession), isTrue);
      expect(AppPermissions.canManageBaseStation(orgSession), isTrue);
      expect(AppPermissions.canAccessDeviceOperations(orgSession), isTrue);
    });

    test('Member session is restricted from organization management', () {
      const memberSession = AppSession(
        accountType: AccountType.member,
        accountId: 'MEM001',
        organizationId: 'ORG001',
        displayName: 'Test Member',
        email: 'member@test.com',
      );

      expect(memberSession.isOrganization, isFalse);
      expect(memberSession.isMember, isTrue);
      expect(
        AppPermissions.canChangeOrganizationPassword(memberSession),
        isFalse,
      );
      expect(AppPermissions.canManageMembers(memberSession), isFalse);
      expect(AppPermissions.canEditOrganization(memberSession), isFalse);
      expect(AppPermissions.canManageBaseStation(memberSession), isFalse);
      expect(AppPermissions.canAccessDeviceOperations(memberSession), isTrue);
    });
  });

  group('Device Models Integrity Test', () {
    test(
      'configuration command records retain transport and status history',
      () {
        final command = AruConfigurationCommand.fromJson('CFG_123', {
          'transport': 'firebase',
          'status': 'PENDING',
          'createdAt': 1000,
          'updatedAt': 1200,
          'baseStationId': 'BASE001',
          'configuration': {
            'configVersion': 4,
            'recording': {'durationSeconds': 30, 'sampleRateHz': 16000},
          },
        });

        expect(command.commandId, 'CFG_123');
        expect(command.transport, 'firebase');
        expect(command.status, 'pending');
        expect(command.requestedAt, 1000);
        expect(command.updatedAt, 1200);
        expect(command.baseStationId, 'BASE001');
        expect(command.configuration['configVersion'], 4);
      },
    );

    test(
      'ARU device model preserves permanent id and display name separation',
      () {
        const aru = AruDevice(
          id: 'ARU001',
          name: 'Hilltop ARU Unit',
          status: DeviceStatus(
            isOnline: true,
            batteryPercent: 88,
            storagePercent: 32,
            gpsActive: true,
            isRecording: false,
          ),
          baseStationId: 'BASE001',
        );

        expect(aru.id, 'ARU001');
        expect(aru.name, 'Hilltop ARU Unit');
        expect(aru.baseStationId, 'BASE001');
        expect(aru.isDemo, isFalse);
      },
    );

    test('Base Station model defaults to non-demo', () {
      const base = BaseStation(
        id: 'BASE001',
        name: 'HQ Station',
        isOnline: true,
        connectedAruCount: 3,
        totalAruCount: 4,
      );

      expect(base.id, 'BASE001');
      expect(base.isDemo, isFalse);
      expect(base.hasAssignments, isTrue);
      expect(base.hasUnreachableArus, isTrue);
    });

    test('Base Station copyWith preserves telemetry when updating counts', () {
      const base = BaseStation(
        id: 'BASE001',
        name: 'HQ Station',
        isOnline: true,
        batteryPercent: 84,
        sdCardMounted: true,
        sdFreePercent: 63,
      );

      final updated = base.copyWith(totalAruCount: 2, connectedAruCount: 1);

      expect(updated.batteryPercent, 84);
      expect(updated.sdCardMounted, isTrue);
      expect(updated.sdFreePercent, 63);
    });

    test(
      'live Base Station status goes offline when its heartbeat is stale',
      () {
        final stale = BaseStation(
          id: 'BASE001',
          name: 'North Base',
          isOnline: true,
          lastSeenAt: DateTime.now().subtract(const Duration(seconds: 91)),
          requireFreshness: true,
        );

        expect(stale.isOnline, isFalse);
      },
    );

    test('ARU reset clears its local LoRa and Base assignment', () {
      const aru = AruDevice(
        id: 'ARU001',
        name: 'Field Unit',
        status: DeviceStatus(
          isOnline: false,
          gpsActive: false,
          isRecording: false,
        ),
        loraAddress: 256,
        networkId: 'network-1',
        baseStationId: 'BASE001',
        baseStationName: 'North Base',
        baseHardwareUid: 'base-hw',
        baseLoraAddress: 1,
        assignmentStatus: 'synced',
      );

      final reset = aru.copyWith(clearLoraAssignment: true);

      expect(reset.id, aru.id);
      expect(reset.name, aru.name);
      expect(reset.loraAddress, isNull);
      expect(reset.networkId, isNull);
      expect(reset.baseStationId, isNull);
      expect(reset.baseStationName, isNull);
      expect(reset.baseHardwareUid, isNull);
      expect(reset.baseLoraAddress, isNull);
      expect(reset.assignmentStatus, isNull);
    });

    test('released LoRa reservations deserialize correctly', () {
      expect(
        LoraReservationStatus.fromWire('RELEASED'),
        LoraReservationStatus.released,
      );
    });
  });
}
