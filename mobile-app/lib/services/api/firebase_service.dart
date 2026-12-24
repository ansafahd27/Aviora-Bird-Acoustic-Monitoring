import '../../core/utils/map_utils.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import '../../core/firebase/rtdb_paths.dart';
import '../../firebase_options.dart';
import '../../models/aru_device.dart';
import '../../models/base_station.dart';
import '../../models/connection_source.dart';
import '../../models/device_status.dart';
import '../../models/lora_reservation.dart';
import '../../models/organization_model.dart';

/// Centralized service for communicating with Firebase Realtime Database (RTDB).
class FirebaseService {
  FirebaseService._();
  static final FirebaseService instance = FirebaseService._();

  FirebaseDatabase? _database;
  bool _initialized = false;

  /// Ensures Firebase and RTDB are properly initialized.
  Future<void> initialize() async {
    if (_initialized) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      _database = FirebaseDatabase.instanceFor(
        app: Firebase.app(),
        databaseURL: DefaultFirebaseOptions.currentPlatform.databaseURL,
      );
      _database?.setPersistenceEnabled(true);
      _initialized = true;
      debugPrint('FirebaseService: Initialized successfully with RTDB');
    } catch (e, stack) {
      debugPrint('FirebaseService: Initialization warning: $e\n$stack');
    }
  }

  FirebaseDatabase? get database {
    try {
      if (Firebase.apps.isEmpty) return null;
      _database ??= FirebaseDatabase.instanceFor(
        app: Firebase.app(),
        databaseURL: DefaultFirebaseOptions.currentPlatform.databaseURL,
      );
      return _database;
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Organizations & Platform operations
  // ---------------------------------------------------------------------------

  /// Read an organization record by [orgId] under `/aviora/organizations/{orgId}`.
  Future<OrganizationModel?> getOrganization(String orgId) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final detailsSnapshot = await db
        .ref(RtdbPaths.organizationDetails(orgId))
        .get();
    final statusSnapshot = await db
        .ref(RtdbPaths.organizationStatus(orgId))
        .get();
    final detailsValue = detailsSnapshot.value;
    final statusValue = statusSnapshot.value;
    if (detailsValue == null && statusValue == null) {
      return null;
    }

    final detailsMap = detailsValue is Map ? detailsValue : {};
    final statusMap = statusValue is Map ? statusValue : {};

    final isActive = statusMap['active'] == true;

    return OrganizationModel(
      orgId: orgId,
      details: OrganizationDetails.fromMap(detailsMap),
      isActive: isActive,
    );
  }

  Future<OrganizationModel?> getOrganizationProfile(String orgId) =>
      getOrganization(orgId);

  /// Update organization details (`/aviora/organizations/{orgId}/details`).
  Future<void> updateOrganizationDetails({
    required String orgId,
    required String name,
    required String contactPerson,
    required String contactEmail,
    String? contactPhone,
    required String notes,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final now = DateTime.now().millisecondsSinceEpoch;
    final updates = {
      '${RtdbPaths.organizationDetails(orgId)}/name': name.trim(),
      '${RtdbPaths.organizationDetails(orgId)}/contactPerson': contactPerson
          .trim(),
      '${RtdbPaths.organizationDetails(orgId)}/contactEmail': contactEmail
          .trim()
          .toLowerCase(),
      if (contactPhone != null)
        '${RtdbPaths.organizationDetails(orgId)}/contactPhone': contactPhone
            .trim(),
      '${RtdbPaths.organizationDetails(orgId)}/notes': notes.trim(),
      '${RtdbPaths.organizationDetails(orgId)}/updatedAt': now,
      // Keep platform index in sync
      '${RtdbPaths.platformOrganization(orgId)}/name': name.trim(),
      '${RtdbPaths.platformOrganization(orgId)}/contactPerson': contactPerson
          .trim(),
      '${RtdbPaths.platformOrganization(orgId)}/contactEmail': contactEmail
          .trim()
          .toLowerCase(),
      if (contactPhone != null)
        '${RtdbPaths.platformOrganization(orgId)}/contactPhone': contactPhone
            .trim(),
      '${RtdbPaths.platformOrganization(orgId)}/updatedAt': now,
    };

    await db.ref().update(updates);
  }

  // ---------------------------------------------------------------------------
  // Base Stations (Organization-scoped)
  // ---------------------------------------------------------------------------

  /// Stream Base Stations of a specific organization (`/aviora/organizations/{orgId}/bases`).
  Stream<List<BaseStation>> streamOrganizationBaseStations(String orgId) {
    final db = database;
    if (db == null) return const Stream.empty();

    final ref = db.ref(RtdbPaths.organizationBases(orgId));
    return ref.onValue.asyncMap((event) async {
      final value = event.snapshot.value;
      if (value == null || value is! Map) return <BaseStation>[];

      // Fetch ARUs to compute connected ARU counts per base.
      Map<String, int> aruCountPerBase = {};
      try {
        final aruSnap = await db.ref(RtdbPaths.organizationArus(orgId)).get();
        if (aruSnap.exists && aruSnap.value is Map) {
          (aruSnap.value as Map).forEach((aruKey, aruVal) {
            if (aruVal is Map) {
              final baseId = aruVal['baseId']?.toString();
              if (baseId != null && baseId.isNotEmpty) {
                aruCountPerBase[baseId] = (aruCountPerBase[baseId] ?? 0) + 1;
              }
            }
          });
        }
      } catch (_) {}

      final list = <BaseStation>[];
      value.forEach((key, val) {
        if (val is Map) {
          try {
            final bs = _parseBaseStation(key.toString(), val);
            final count = aruCountPerBase[bs.id] ?? 0;
            list.add(
              bs.copyWith(totalAruCount: count, connectedAruCount: count),
            );
          } catch (e) {
            debugPrint('Error parsing BaseStation $key: $e');
          }
        }
      });
      return list;
    });
  }

  /// Fetch Base Stations snapshot once for [orgId].
  Future<List<BaseStation>> fetchOrganizationBaseStations(String orgId) async {
    final db = database;
    if (db == null) return [];

    try {
      // Fetch bases and ARUs concurrently to compute connected ARU counts.
      final results = await Future.wait([
        db.ref(RtdbPaths.organizationBases(orgId)).get(),
        db.ref(RtdbPaths.organizationArus(orgId)).get(),
      ]);
      final baseSnap = results[0];
      final aruSnap = results[1];

      if (!baseSnap.exists ||
          baseSnap.value == null ||
          baseSnap.value is! Map) {
        return [];
      }

      // Count ARUs per base ID.
      final aruCountPerBase = <String, int>{};
      if (aruSnap.exists && aruSnap.value is Map) {
        (aruSnap.value as Map).forEach((aruKey, aruVal) {
          if (aruVal is Map) {
            final baseId = aruVal['baseId']?.toString();
            if (baseId != null && baseId.isNotEmpty) {
              aruCountPerBase[baseId] = (aruCountPerBase[baseId] ?? 0) + 1;
            }
          }
        });
      }

      final list = <BaseStation>[];
      (baseSnap.value as Map).forEach((key, val) {
        if (val is Map) {
          try {
            final bs = _parseBaseStation(key.toString(), val);
            final count = aruCountPerBase[bs.id] ?? 0;
            list.add(
              bs.copyWith(totalAruCount: count, connectedAruCount: count),
            );
          } catch (_) {}
        }
      });
      return list;
    } catch (e) {
      debugPrint('Error fetching base stations: $e');
      return [];
    }
  }

  /// Sends a command to a Base Station at `/aviora/organizations/{orgId}/bases/{baseId}/commands/{commandId}`
  /// and listens for acknowledgment status ('ACCEPTED', 'EXECUTED', 'COMPLETED', 'FAILED').
  Stream<String> sendBaseStationCommand({
    required String orgId,
    required String baseId,
    required String command,
    required String requestedBy,
  }) async* {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final commandsRef = db.ref(
      RtdbPaths.organizationBaseCommands(orgId, baseId),
    );
    final newCmdRef = commandsRef.push();
    final now = DateTime.now().millisecondsSinceEpoch;

    final commandData = {
      'command': command,
      'status': 'PENDING',
      'requestedBy': requestedBy,
      'createdAt': now,
    };

    await newCmdRef.set(commandData);
    yield 'PENDING';

    yield* newCmdRef.child('status').onValue.map((event) {
      final val = event.snapshot.value;
      return val?.toString() ?? 'PENDING';
    });
  }

  // ---------------------------------------------------------------------------
  // ARUs (Organization-scoped with live device status)
  // ---------------------------------------------------------------------------

  /// Stream ARUs assigned to an organization (`/aviora/organizations/{orgId}/arus`).
  Stream<List<AruDevice>> streamOrganizationArus(String orgId) {
    final db = database;
    if (db == null) return const Stream.empty();

    final orgArusRef = db.ref(RtdbPaths.organizationArus(orgId));
    return orgArusRef.onValue.map((event) {
      final value = event.snapshot.value;
      if (value == null || value is! Map) return <AruDevice>[];

      final list = <AruDevice>[];
      value.forEach((key, val) {
        if (val is Map) {
          try {
            list.add(_parseAruDevice(key.toString(), val));
          } catch (e) {
            debugPrint('Error parsing org ARU: $e');
          }
        }
      });
      return list;
    });
  }

  /// Fetch ARUs snapshot once for [orgId].
  Future<List<AruDevice>> fetchOrganizationArus(String orgId) async {
    final db = database;
    if (db == null) return [];

    try {
      final snapshot = await db.ref(RtdbPaths.organizationArus(orgId)).get();
      if (!snapshot.exists ||
          snapshot.value == null ||
          snapshot.value is! Map) {
        return [];
      }

      final list = <AruDevice>[];
      (snapshot.value as Map).forEach((key, val) {
        if (val is Map) {
          try {
            list.add(_parseAruDevice(key.toString(), val));
          } catch (_) {}
        }
      });
      return list;
    } catch (e) {
      debugPrint('Error fetching org ARUs: $e');
      return [];
    }
  }

  /// Check whether an ARU is registered in global registry.
  /// Returns a map with { registered: bool, organizationId: String?, displayName: String? }
  Future<Map<String, dynamic>?> checkAruRegistry(String deviceId) async {
    final db = database;
    if (db == null) return null;

    try {
      final snapshot = await db.ref(RtdbPaths.aruRegistryItem(deviceId)).get();
      if (!snapshot.exists ||
          snapshot.value == null ||
          snapshot.value is! Map) {
        return null;
      }
      final data = snapshot.value as Map;
      return {
        'registered': data['registered'] == true,
        'organizationId': data['organizationId']?.toString(),
        'displayName': data['displayName']?.toString(),
        'baseId': data['baseId']?.toString(),
      };
    } catch (e) {
      debugPrint('Error checking ARU registry for $deviceId: $e');
      return null;
    }
  }

  /// Atomically allocate a unique LoRa address for a Base Station (`0x0001`–`0x00FF`)
  /// or an ARU (`0x0100`–`0x7FFF`) within [networkId]. Never recycles addresses.
  Future<int> allocateLoraAddress({
    required bool isBaseStation,
    String networkId = 'default',
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final minAddr = isBaseStation ? 0x0001 : 0x0100;
    final maxAddr = isBaseStation ? 0x00FF : 0x7FFF;
    final path = isBaseStation
        ? RtdbPaths.loraNextBaseAddress(networkId)
        : RtdbPaths.loraNextAruAddress(networkId);

    final ref = db.ref(path);
    final result = await ref.runTransaction((current) {
      final next = (current is int)
          ? current
          : (current is num ? current.toInt() : minAddr);
      if (next > maxAddr) {
        return Transaction.abort();
      }
      return Transaction.success(next + 1);
    });

    if (!result.committed) {
      throw StateError(
        isBaseStation
            ? 'LoRa Base Station address pool (0x0001–0x00FF) exhausted.'
            : 'LoRa ARU address pool (0x0100–0x7FFF) exhausted.',
      );
    }

    final storedNext = result.snapshot.value;
    final nextInt = storedNext is int
        ? storedNext
        : (storedNext is num ? storedNext.toInt() : minAddr + 1);
    return nextInt - 1;
  }

  /// Atomically reserve a LoRa address under `/aviora/organizations/{orgId}/networks/{networkId}/reservations/{reservationId}`
  /// with idempotency via [requestId].
  Future<LoraReservation> reserveLoraAddress({
    required String organizationId,
    String networkId = 'default',
    required bool isBaseStation,
    required String requestId,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final deviceType = isBaseStation ? 'BASE' : 'ARU';
    final reservationsRef = db.ref(
      RtdbPaths.organizationReservations(organizationId, networkId),
    );

    // Reuse an existing reservation when a request is retried.
    final reservationRef = reservationsRef.child(requestId);
    final existingSnap = await reservationRef.get();
    if (existingSnap.exists && existingSnap.value is Map) {
      final data = normalizeMap(existingSnap.value);
      if (data['status']?.toString().toUpperCase() != 'RELEASED' &&
          (data['requestId']?.toString() == requestId ||
              data['requestId'] == null)) {
        data['reservationId'] = requestId;
        return LoraReservation.fromJson(data);
      }
    }

    final reservationSnapshot = await reservationsRef.get();
    for (final child in reservationSnapshot.children) {
      if (child.key == null || child.value is! Map) continue;
      final data = normalizeMap(child.value);
      if (data['status']?.toString().toUpperCase() != 'RELEASED' &&
          data['requestId']?.toString() == requestId) {
        data['reservationId'] = child.key;
        return LoraReservation.fromJson(data);
      }
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    for (final child in reservationSnapshot.children) {
      if (child.key == null || child.value is! Map) continue;
      final data = normalizeMap(child.value);
      if (data['status']?.toString().toUpperCase() != 'RELEASED' ||
          data['deviceType']?.toString().toUpperCase() != deviceType) {
        continue;
      }

      final releasedRef = reservationsRef.child(child.key!);
      final reclaimed = await releasedRef.runTransaction((current) {
        if (current is! Map) return Transaction.abort();
        final currentData = normalizeMap(current);
        if (currentData['status']?.toString().toUpperCase() != 'RELEASED' ||
            currentData['deviceType']?.toString().toUpperCase() != deviceType) {
          return Transaction.abort();
        }
        currentData
          ..['requestId'] = requestId
          ..['organizationId'] = organizationId
          ..['networkId'] = networkId
          ..['status'] = LoraReservationStatus.reserved.wireValue
          ..['createdAt'] = now
          ..['reservationId'] = child.key;
        currentData.remove('releasedAt');
        currentData.remove('deviceId');
        currentData.remove('hardwareUid');
        return Transaction.success(currentData);
      });
      if (reclaimed.committed && reclaimed.snapshot.value is Map) {
        return LoraReservation.fromJson(
          normalizeMap(reclaimed.snapshot.value)..['reservationId'] = child.key,
        );
      }
    }

    final minAddr = isBaseStation ? 0x0001 : 0x0100;
    final maxAddr = isBaseStation ? 0x00FF : 0x7FFF;
    final counterPath = isBaseStation
        ? RtdbPaths.organizationBaseNextAddress(organizationId, networkId)
        : RtdbPaths.organizationAruNextAddress(organizationId, networkId);

    final counterResult = await db.ref(counterPath).runTransaction((current) {
      final next = (current is int)
          ? current
          : (current is num ? current.toInt() : minAddr);
      if (next > maxAddr) {
        return Transaction.abort();
      }
      return Transaction.success(next + 1);
    });

    if (!counterResult.committed) {
      throw StateError(
        isBaseStation
            ? 'LoRa Base Station address pool (1–255) exhausted.'
            : 'LoRa ARU address pool (256–32767) exhausted.',
      );
    }

    final storedNext = counterResult.snapshot.value;
    final nextInt = storedNext is int
        ? storedNext
        : (storedNext is num ? storedNext.toInt() : minAddr + 1);
    final allocatedAddress = nextInt - 1;

    final reservationId = existingSnap.exists ? '${requestId}_$now' : requestId;

    final reservation = LoraReservation(
      reservationId: reservationId,
      requestId: requestId,
      organizationId: organizationId,
      networkId: networkId,
      deviceType: deviceType,
      loraAddress: allocatedAddress,
      status: LoraReservationStatus.reserved,
      createdAt: now,
    );

    await reservationsRef.child(reservationId).set(reservation.toJson());
    return reservation;
  }

  /// Bind a [hardwareUid] to an existing reservation.
  Future<void> bindReservationToHardwareUid({
    required String organizationId,
    String networkId = 'default',
    required String reservationId,
    required String hardwareUid,
    String? deviceId,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final path = RtdbPaths.organizationReservation(
      organizationId,
      networkId,
      reservationId,
    );
    await db.ref(path).update({
      'hardwareUid': hardwareUid.trim(),
      if (deviceId != null && deviceId.isNotEmpty) 'deviceId': deviceId.trim(),
      'status': LoraReservationStatus.bound.wireValue,
    });
  }

  /// Mark a reservation as PROVISIONED after the device confirms saving in NVS.
  Future<void> finalizeReservation({
    required String organizationId,
    String networkId = 'default',
    required String reservationId,
    String? deviceId,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final path = RtdbPaths.organizationReservation(
      organizationId,
      networkId,
      reservationId,
    );
    await db.ref(path).update({
      if (deviceId != null && deviceId.isNotEmpty) 'deviceId': deviceId.trim(),
      'status': LoraReservationStatus.provisioned.wireValue,
      'provisionedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Check whether [deviceId] is already registered in [orgId].
  Future<bool> isAruIdAvailable({
    required String orgId,
    required String deviceId,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');
    final snap = await db
        .ref(RtdbPaths.organizationAru(orgId, deviceId.trim()))
        .get();
    return !snap.exists;
  }

  /// Check whether [baseId] is already registered in [orgId].
  Future<bool> isBaseIdAvailable({
    required String orgId,
    required String baseId,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');
    final snap = await db
        .ref(RtdbPaths.organizationBase(orgId, baseId.trim().toUpperCase()))
        .get();
    return !snap.exists;
  }

  /// Register an ARU into both organization node and global device registry.
  Future<void> registerAru({
    required String orgId,
    required String deviceId,
    required String displayName,
    String? hardwareUid,
    int? loraAddress,
    String networkId = 'default',
    String? baseId,
    String? bleRemoteId,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final now = DateTime.now().millisecondsSinceEpoch;

    final updates = <String, dynamic>{
      // 1. Organization ARU record
      '${RtdbPaths.organizationAru(orgId, deviceId)}/deviceId': deviceId,
      '${RtdbPaths.organizationAru(orgId, deviceId)}/displayName': displayName,
      if (hardwareUid != null && hardwareUid.isNotEmpty)
        '${RtdbPaths.organizationAru(orgId, deviceId)}/hardwareUid':
            hardwareUid,
      '${RtdbPaths.organizationAru(orgId, deviceId)}/loraAddress': ?loraAddress,
      '${RtdbPaths.organizationAru(orgId, deviceId)}/networkId': networkId,
      '${RtdbPaths.organizationAru(orgId, deviceId)}/organizationId': orgId,
      '${RtdbPaths.organizationAru(orgId, deviceId)}/baseId': baseId ?? '',
      '${RtdbPaths.organizationAru(orgId, deviceId)}/bleRemoteId':
          bleRemoteId ?? '',
      '${RtdbPaths.organizationAru(orgId, deviceId)}/status/state': 'Active',
      '${RtdbPaths.organizationAru(orgId, deviceId)}/registeredAt': now,

      // 2. Global Device Registry record
      '${RtdbPaths.aruRegistryItem(deviceId)}/deviceId': deviceId,
      '${RtdbPaths.aruRegistryItem(deviceId)}/deviceType': 'ARU',
      '${RtdbPaths.aruRegistryItem(deviceId)}/displayName': displayName,
      if (hardwareUid != null && hardwareUid.isNotEmpty)
        '${RtdbPaths.aruRegistryItem(deviceId)}/hardwareUid': hardwareUid,
      '${RtdbPaths.aruRegistryItem(deviceId)}/loraAddress': ?loraAddress,
      '${RtdbPaths.aruRegistryItem(deviceId)}/networkId': networkId,
      '${RtdbPaths.aruRegistryItem(deviceId)}/organizationId': orgId,
      '${RtdbPaths.aruRegistryItem(deviceId)}/baseId': baseId ?? '',
      '${RtdbPaths.aruRegistryItem(deviceId)}/registered': true,
      '${RtdbPaths.aruRegistryItem(deviceId)}/registeredAt': now,
    };

    await db.ref().update(updates);
  }

  /// Update an ARU's user-editable display name and assigned base station.
  Future<void> updateAru({
    required String orgId,
    required String deviceId,
    required String newDisplayName,
    String? baseId,
    int? loraAddress,
    String? networkId,
    String? assignmentStatus,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final updates = <String, dynamic>{
      '${RtdbPaths.organizationAru(orgId, deviceId)}/displayName':
          newDisplayName.trim(),
      '${RtdbPaths.organizationAru(orgId, deviceId)}/baseId':
          baseId?.trim() ?? '',
      '${RtdbPaths.aruRegistryItem(deviceId)}/displayName': newDisplayName
          .trim(),
      '${RtdbPaths.aruRegistryItem(deviceId)}/baseId': baseId?.trim() ?? '',
      if (loraAddress != null) ...{
        '${RtdbPaths.organizationAru(orgId, deviceId)}/loraAddress':
            loraAddress,
        '${RtdbPaths.aruRegistryItem(deviceId)}/loraAddress': loraAddress,
      },
      if (networkId != null) ...{
        '${RtdbPaths.organizationAru(orgId, deviceId)}/networkId': networkId,
        '${RtdbPaths.aruRegistryItem(deviceId)}/networkId': networkId,
      },
      '${RtdbPaths.organizationAru(orgId, deviceId)}/assignmentStatus':
          ?assignmentStatus,
    };

    await db.ref().update(updates);

    final saved = await db
        .ref(RtdbPaths.organizationAru(orgId, deviceId))
        .get();
    final savedName = saved.child('displayName').value?.toString();
    if (savedName != newDisplayName.trim()) {
      throw StateError(
        'Firebase did not persist the ARU display name at the organization path.',
      );
    }
  }

  /// Persist the latest configuration applied locally over BLE.
  Future<void> updateAruLastConfiguration({
    required String orgId,
    required String deviceId,
    required Map<String, dynamic> configuration,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final now = DateTime.now().millisecondsSinceEpoch;
    final aruPath = RtdbPaths.organizationAru(orgId, deviceId);
    final updates = <String, dynamic>{
      'lastConfiguration': configuration,
      'lastConfigurationAt': now,
    };
    debugPrint(
      'FirebaseService: updating $aruPath with keys ${updates.keys.toList()}',
    );
    await db.ref(aruPath).update(updates);
  }

  Future<void> saveAruConfigurationCommand({
    required String orgId,
    required String deviceId,
    required AruConfigurationCommand command,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final path =
        '${RtdbPaths.organizationAru(orgId, deviceId)}/configurationCommands/'
        '${command.commandId}';
    await db.ref(path).set(command.toJson());
  }

  /// Publishes a status snapshot collected directly from an ARU.
  Future<void> updateAruStatus({
    required String orgId,
    required String deviceId,
    required Map<String, dynamic> status,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    await db
        .ref(RtdbPaths.organizationAru(orgId, deviceId))
        .child('status')
        .update(status);
  }

  /// Update an ARU's user-editable display name.
  Future<void> updateAruDisplayName({
    required String orgId,
    required String deviceId,
    required String newDisplayName,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');
    final displayName = newDisplayName.trim();
    await db.ref(RtdbPaths.organizationAru(orgId, deviceId)).update({
      'displayName': displayName,
    });
    final saved = await db
        .ref(RtdbPaths.organizationAru(orgId, deviceId))
        .child('displayName')
        .get();
    if (saved.value?.toString() != displayName) {
      throw StateError(
        'Firebase did not persist the ARU display name at the organization path.',
      );
    }
  }

  /// Delete / Unregister an ARU from the organization and clear its registry assignment.
  Future<void> deleteAru({
    required String orgId,
    required String deviceId,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final registrationRef = db.ref(RtdbPaths.organizationAru(orgId, deviceId));
    final registrationSnapshot = await registrationRef.get();
    final registration = registrationSnapshot.value is Map
        ? normalizeMap(registrationSnapshot.value)
        : <String, dynamic>{};
    final networkId = registration['networkId']?.toString() ?? 'default';
    final loraAddress = registration['loraAddress'];
    final reservationsRef = db.ref(
      RtdbPaths.organizationReservations(orgId, networkId),
    );
    final reservationsSnapshot = await reservationsRef.get();

    final updates = <String, dynamic>{
      RtdbPaths.organizationAru(orgId, deviceId): null,
      RtdbPaths.aruRegistryItem(deviceId): null,
      'devices/$deviceId': null,
    };
    for (final child in reservationsSnapshot.children) {
      if (child.key == null || child.value is! Map) continue;
      final reservation = normalizeMap(child.value);
      if (reservation['deviceType']?.toString().toUpperCase() != 'ARU') {
        continue;
      }
      final matchesDevice = reservation['deviceId']?.toString() == deviceId;
      final matchesAddress =
          loraAddress is num &&
          (reservation['deviceId'] == null ||
              reservation['deviceId']?.toString().isEmpty == true) &&
          reservation['loraAddress'] is num &&
          (reservation['loraAddress'] as num).toInt() == loraAddress.toInt();
      if (matchesDevice || matchesAddress) {
        final reservationPath =
            '${RtdbPaths.organizationReservations(orgId, networkId)}/${child.key}';
        updates['$reservationPath/status'] =
            LoraReservationStatus.released.wireValue;
        updates['$reservationPath/releasedAt'] =
            DateTime.now().millisecondsSinceEpoch;
        break;
      }
    }

    await db.ref().update(updates);
  }

  /// Create or register a Base Station in the organization and registry.
  Future<void> registerBaseStation({
    required String orgId,
    required String baseId,
    required String displayName,
    String? hardwareUid,
    int? loraAddress,
    String networkId = 'default',
    String? location,
    double? latitude,
    double? longitude,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final now = DateTime.now().millisecondsSinceEpoch;
    final bId = baseId.trim().toUpperCase();

    final updates = <String, dynamic>{
      // Organization base record
      '${RtdbPaths.organizationBase(orgId, bId)}/baseId': bId,
      '${RtdbPaths.organizationBase(orgId, bId)}/displayName': displayName
          .trim(),
      if (hardwareUid != null && hardwareUid.isNotEmpty)
        '${RtdbPaths.organizationBase(orgId, bId)}/hardwareUid': hardwareUid,
      '${RtdbPaths.organizationBase(orgId, bId)}/loraAddress': ?loraAddress,
      '${RtdbPaths.organizationBase(orgId, bId)}/networkId': networkId,
      '${RtdbPaths.organizationBase(orgId, bId)}/organizationId': orgId,
      '${RtdbPaths.organizationBase(orgId, bId)}/location':
          location?.trim() ?? '',
      '${RtdbPaths.organizationBase(orgId, bId)}/latitude': ?latitude,
      '${RtdbPaths.organizationBase(orgId, bId)}/longitude': ?longitude,
      '${RtdbPaths.organizationBase(orgId, bId)}/status/state': 'Registered',
      '${RtdbPaths.organizationBase(orgId, bId)}/registeredAt': now,
      // Global deviceRegistry record
      '${RtdbPaths.baseRegistryItem(bId)}/baseId': bId,
      '${RtdbPaths.baseRegistryItem(bId)}/displayName': displayName.trim(),
      if (hardwareUid != null && hardwareUid.isNotEmpty)
        '${RtdbPaths.baseRegistryItem(bId)}/hardwareUid': hardwareUid,
      '${RtdbPaths.baseRegistryItem(bId)}/loraAddress': ?loraAddress,
      '${RtdbPaths.baseRegistryItem(bId)}/networkId': networkId,
      '${RtdbPaths.baseRegistryItem(bId)}/organizationId': orgId,
      '${RtdbPaths.baseRegistryItem(bId)}/location': location?.trim() ?? '',
      '${RtdbPaths.baseRegistryItem(bId)}/latitude': ?latitude,
      '${RtdbPaths.baseRegistryItem(bId)}/longitude': ?longitude,
      '${RtdbPaths.baseRegistryItem(bId)}/registered': true,
      '${RtdbPaths.baseRegistryItem(bId)}/registeredAt': now,
    };

    await db.ref().update(updates);
  }

  /// Update a Base Station's display name and location.
  Future<void> updateBaseStation({
    required String orgId,
    required String baseId,
    required String newDisplayName,
    String? location,
    double? latitude,
    double? longitude,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    final updates = <String, dynamic>{
      '${RtdbPaths.organizationBase(orgId, baseId)}/displayName': newDisplayName
          .trim(),
      if (location != null)
        '${RtdbPaths.organizationBase(orgId, baseId)}/location': location
            .trim(),
      '${RtdbPaths.organizationBase(orgId, baseId)}/latitude': ?latitude,
      '${RtdbPaths.organizationBase(orgId, baseId)}/longitude': ?longitude,
      '${RtdbPaths.baseRegistryItem(baseId)}/displayName': newDisplayName
          .trim(),
      if (location != null)
        '${RtdbPaths.baseRegistryItem(baseId)}/location': location.trim(),
      '${RtdbPaths.baseRegistryItem(baseId)}/latitude': ?latitude,
      '${RtdbPaths.baseRegistryItem(baseId)}/longitude': ?longitude,
    };

    await db.ref().update(updates);
  }

  /// Ensure a Base Station's network ID is stored on both Firebase records.
  Future<void> updateBaseStationNetworkId({
    required String orgId,
    required String baseId,
    required String networkId,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');
    final normalizedNetworkId = networkId.trim();
    if (normalizedNetworkId.isEmpty) {
      throw ArgumentError.value(networkId, 'networkId', 'Must not be empty.');
    }

    final normalizedBaseId = baseId.trim().toUpperCase();
    await db.ref().update({
      '${RtdbPaths.organizationBase(orgId, normalizedBaseId)}/networkId':
          normalizedNetworkId,
      '${RtdbPaths.baseRegistryItem(normalizedBaseId)}/networkId':
          normalizedNetworkId,
    });
  }

  /// Delete / Unregister a Base Station from the organization.
  Future<void> deleteBaseStation({
    required String orgId,
    required String baseId,
  }) async {
    final db = database;
    if (db == null) throw StateError('Database not initialized');

    await db
        .ref(
          '${RtdbPaths.organizationBase(orgId, baseId)}/status/resetRequested',
        )
        .set(true);
    await Future<void>.delayed(const Duration(seconds: 35));

    final updates = <String, dynamic>{
      RtdbPaths.organizationBase(orgId, baseId): null,
      RtdbPaths.baseRegistryItem(baseId): null,
    };

    await db.ref().update(updates);
  }

  /// Fetch devices snapshot from legacy root `/devices` if present.
  Future<List<AruDevice>> fetchDevices() async {
    final db = database;
    if (db == null) return [];
    try {
      final snapshot = await db.ref('devices').get();
      if (!snapshot.exists ||
          snapshot.value == null ||
          snapshot.value is! Map) {
        return [];
      }
      final map = snapshot.value as Map<dynamic, dynamic>;
      final list = <AruDevice>[];
      map.forEach((k, v) {
        if (v is Map) {
          try {
            list.add(_parseAruDevice(k.toString(), v));
          } catch (_) {}
        }
      });
      return list;
    } catch (_) {
      return [];
    }
  }

  /// Listen to live status updates of a specific device.
  Stream<DeviceStatus?> streamDeviceStatus(String deviceId) {
    final db = database;
    if (db == null) return const Stream.empty();
    final ref = db.ref('devices/$deviceId/status');
    return ref.onValue.map((event) {
      final val = event.snapshot.value;
      if (val == null || val is! Map) return null;
      return _parseDeviceStatus(val);
    });
  }

  Future<DeviceStatus?> fetchRegisteredAruStatus({
    required String orgId,
    required String deviceId,
  }) async {
    final db = database;
    if (db == null) return null;
    final snapshot = await db
        .ref('${RtdbPaths.organizationAru(orgId, deviceId)}/status')
        .get();
    final value = snapshot.value;
    if (value is! Map) return null;
    return _parseDeviceStatus(value);
  }

  /// Send remote command to `/Commands/{deviceId}/current`.
  Future<void> sendRemoteCommand({
    required String deviceId,
    required String commandType,
    Map<String, dynamic>? parameters,
  }) async {
    final db = database;
    if (db == null) throw StateError('Firebase RTDB not initialized');

    final ref = db.ref('Commands/$deviceId/current');
    final commandId = 'CMD_${DateTime.now().millisecondsSinceEpoch}';

    await ref.set({
      'commandId': commandId,
      'type': commandType,
      'status': 'pending',
      'parameters': parameters ?? {},
      'requestedAt': DateTime.now().toIso8601String(),
    });
  }

  // ---------------------------------------------------------------------------
  // Helper parsers
  // ---------------------------------------------------------------------------

  AruDevice _parseAruDevice(String deviceId, Map<dynamic, dynamic> map) {
    final statusMap = map['status'] is Map ? map['status'] as Map : null;
    final status = statusMap != null
        ? _parseDeviceStatus(statusMap)
        : DeviceStatus.offline();

    String? nonEmptyString(dynamic value) {
      final text = value?.toString().trim();
      return text == null || text.isEmpty ? null : text;
    }

    final name =
        nonEmptyString(map['displayName']) ??
        nonEmptyString(map['bleName']) ??
        nonEmptyString(map['name']) ??
        'Aviora-$deviceId';

    final regAt = map['registeredAt'] is num
        ? DateTime.fromMillisecondsSinceEpoch(
            (map['registeredAt'] as num).toInt(),
          )
        : null;

    final lastConfiguration = normalizeMapOrNull(map['lastConfiguration']);
    final lastConfigurationAt = map['lastConfigurationAt'] is num
        ? DateTime.fromMillisecondsSinceEpoch(
            (map['lastConfigurationAt'] as num).toInt(),
          )
        : null;
    final configurationCommands = <AruConfigurationCommand>[];
    final rawConfigurationCommands = map['configurationCommands'];
    if (rawConfigurationCommands is Map) {
      rawConfigurationCommands.forEach((key, value) {
        if (value is Map) {
          configurationCommands.add(
            AruConfigurationCommand.fromJson(key.toString(), value),
          );
        }
      });
      configurationCommands.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    }

    return AruDevice(
      id: deviceId,
      name: name,
      bleRemoteId: map['bleRemoteId'] as String? ?? '',
      serialNumber: map['serialNumber'] as String?,
      hardwareUid: map['hardwareUid'] as String?,
      loraAddress: (map['loraAddress'] as num?)?.toInt(),
      networkId: map['networkId'] as String?,
      organizationId: map['organizationId'] as String?,
      status: status,
      connectionSource: ConnectionSource.cloud,
      lastConfiguration: lastConfiguration,
      lastConfigurationAt: lastConfigurationAt,
      configurationCommands: configurationCommands.take(10).toList(),
      baseStationId: map['baseId'] as String?,
      assignmentStatus: map['assignmentStatus']?.toString(),
      registeredAt: regAt,
      firmwareVersion: map['appliedConfigVersion']?.toString() ?? '1.0',
      isDemo: false,
    );
  }

  BaseStation _parseBaseStation(String baseId, Map<dynamic, dynamic> map) {
    final rawStatus = map['status'];
    final status = rawStatus is Map ? rawStatus : const <dynamic, dynamic>{};
    final state = (status['state'] ?? map['state'])?.toString().toUpperCase();
    final isOnline =
        status['isOnline'] == true ||
        status['connectionStatus']?.toString().toUpperCase() == 'ONLINE' ||
        state == 'ACTIVE' ||
        state == 'ONLINE' ||
        state == 'HEARTBEAT';
    final batteryRaw = status['batteryPercent'] ?? map['batteryPercent'];
    final sdMountedRaw =
        status['sdCardMounted'] ??
        status['sdMounted'] ??
        map['sdCardMounted'] ??
        map['sdMounted'];
    final sdFreeRaw =
        status['sdCardFreePercent'] ??
        status['sdFreePercent'] ??
        map['sdCardFreePercent'] ??
        map['sdFreePercent'];
    final networkId =
        map['networkId'] ??
        map['network_id'] ??
        status['networkId'] ??
        status['network_id'];
    final details = map['details'] is Map
        ? map['details'] as Map
        : const <dynamic, dynamic>{};
    final lastSeenMs = status['lastSeenMs'];
    final lastSeenSeconds = status['lastSeen'];

    final lastCommRaw = map['lastCommunication'] ?? map['lastContactMillis'];
    final lastComm = lastCommRaw is num
        ? DateTime.fromMillisecondsSinceEpoch(lastCommRaw.toInt())
        : null;
    final lastSeenAt = lastSeenMs is num
        ? DateTime.fromMillisecondsSinceEpoch(lastSeenMs.toInt())
        : null;
    final lastSeenTime = lastSeenSeconds is num
        ? DateTime.fromMillisecondsSinceEpoch((lastSeenSeconds * 1000).toInt())
        : null;

    final locationValue = map['location'];
    final locationName = locationValue is Map
        ? locationValue['name']?.toString()
        : locationValue?.toString();

    return BaseStation(
      id: baseId,
      name:
          details['displayName'] as String? ??
          map['displayName'] as String? ??
          map['name'] as String? ??
          'Base $baseId',
      isOnline: isOnline,
      hardwareUid: map['hardwareUid']?.toString(),
      loraAddress: (map['loraAddress'] as num?)?.toInt(),
      networkId: networkId?.toString().trim(),
      organizationId: map['organizationId']?.toString(),
      location: locationName,
      latitude:
          (map['latitude'] as num?)?.toDouble() ??
          ((map['location'] is Map)
              ? (map['location']['latitude'] as num?)?.toDouble()
              : null),
      longitude:
          (map['longitude'] as num?)?.toDouble() ??
          ((map['location'] is Map)
              ? (map['location']['longitude'] as num?)?.toDouble()
              : null),
      connectedAruCount: (map['connectedAruCount'] as num?)?.toInt() ?? 0,
      totalAruCount: (map['totalAruCount'] as num?)?.toInt() ?? 0,
      lastCommunication: lastSeenAt ?? lastSeenTime ?? lastComm,
      lastSeenAt: lastSeenAt,
      requireFreshness: true,
      firmwareVersion: map['firmwareVersion']?.toString() ?? '1.0',
      batteryPercent: batteryRaw is num
          ? batteryRaw.toInt().clamp(0, 100)
          : null,
      sdCardMounted: sdMountedRaw is bool ? sdMountedRaw : null,
      sdFreePercent: sdFreeRaw is num
          ? (sdFreeRaw.toInt() == -1 ? -1 : sdFreeRaw.toInt().clamp(0, 100))
          : sdMountedRaw == false
          ? -1
          : null,
      isDemo: false,
    );
  }

  DeviceStatus _parseDeviceStatus(Map<dynamic, dynamic> map) {
    final stateStr = map['state']?.toString().toUpperCase() ?? '';
    final stateCode = map['stateCode']?.toString().toUpperCase() ?? '';
    final isOnline =
        stateStr == 'ACTIVE' ||
        stateStr == 'HEARTBEAT' ||
        stateCode == 'ACT' ||
        stateCode == 'HEARTBEAT';

    final isRecording =
        stateStr == 'REC' || stateCode == 'REC' || stateStr == 'RECORDING';

    final batteryRaw = map['batteryPercent'] ?? map['battery'];
    final batteryPercent = (batteryRaw is num)
        ? batteryRaw.toInt().clamp(0, 100)
        : null;

    final storageRaw = map['sdCard'] ?? map['storagePercent'];
    final storagePercent = (storageRaw is num)
        ? storageRaw.toInt().clamp(0, 100)
        : null;

    final lat = (map['latitude'] as num?)?.toDouble();
    final lng = (map['longitude'] as num?)?.toDouble();

    final lastSyncRaw = map['lastSync'] ?? map['lastSyncMillis'];
    final lastSync = lastSyncRaw is num
        ? DateTime.fromMillisecondsSinceEpoch(lastSyncRaw.toInt())
        : (lastSyncRaw is String ? DateTime.tryParse(lastSyncRaw) : null);

    final lastHbRaw = map['lastHeartbeat'] ?? map['lastHeartbeatMillis'];
    final lastHeartbeat = lastHbRaw is num
        ? DateTime.fromMillisecondsSinceEpoch(lastHbRaw.toInt())
        : (lastHbRaw is String ? DateTime.tryParse(lastHbRaw) : null);

    final lastCommRaw =
        map['lastCommunication'] ??
        map['lastContactMillis'] ??
        map['updatedAt'] ??
        map['timestamp'];
    final lastCommunication = lastCommRaw is num
        ? DateTime.fromMillisecondsSinceEpoch(lastCommRaw.toInt())
        : (lastCommRaw is String ? DateTime.tryParse(lastCommRaw) : null);

    final hasTelemetry =
        batteryPercent != null ||
        storagePercent != null ||
        lastHeartbeat != null ||
        lastCommunication != null;
    final hasConfiguration =
        map.containsKey('recordSec') ||
        map.containsKey('recordingDurationSec') ||
        map.containsKey('sampleRateHz') ||
        map.containsKey('recordingEnabled') ||
        map.containsKey('playEnabled') ||
        map.containsKey('playSec') ||
        map.containsKey('playRep') ||
        map.containsKey('playVol') ||
        map.containsKey('dutyWindows');

    return DeviceStatus(
      isOnline: isOnline,
      batteryPercent: batteryPercent,
      storagePercent: storagePercent,
      gpsActive: lat != null && lng != null && (lat != 0.0 || lng != 0.0),
      isRecording: isRecording,
      lastSync: lastSync,
      lastHeartbeat: lastHeartbeat,
      lastCommunication: lastCommunication ?? lastHeartbeat ?? lastSync,
      firmwareVersion:
          map['appliedConfigVersion']?.toString() ??
          map['firmwareVersion']?.toString(),
      hasTelemetry: hasTelemetry,
      currentConfiguration: hasConfiguration
          ? {
              'recordSec': map['recordSec'],
              'recordingDurationSec': map['recordingDurationSec'],
              'recordingEnabled': map['recordingEnabled'],
              'sampleRateHz': map['sampleRateHz'],
              'playEnabled': map['playEnabled'],
              'playbackEnabled': map['playbackEnabled'],
              'playSec': map['playSec'],
              'playbackDurationSec': map['playbackDurationSec'],
              'playRep': map['playRep'],
              'playbackRepetitions': map['playbackRepetitions'],
              'playVol': map['playVol'],
              'playbackVolume': map['playbackVolume'],
              'dutyWindows': map['dutyWindows'],
            }
          : null,
    );
  }
}
