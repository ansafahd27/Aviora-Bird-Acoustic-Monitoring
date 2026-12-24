import 'dart:convert';

class AruDutyWindow {
  const AruDutyWindow({
    required this.enabled,
    required this.startHour,
    required this.startMinute,
    required this.endHour,
    required this.endMinute,
  });

  final bool enabled;
  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;

  AruDutyWindow copyWith({
    bool? enabled,
    int? startHour,
    int? startMinute,
    int? endHour,
    int? endMinute,
  }) {
    return AruDutyWindow(
      enabled: enabled ?? this.enabled,
      startHour: startHour ?? this.startHour,
      startMinute: startMinute ?? this.startMinute,
      endHour: endHour ?? this.endHour,
      endMinute: endMinute ?? this.endMinute,
    );
  }

  String toCommandString(String windowId) {
    // SET|D1|<enabled>|<startHour>|<startMinute>|<endHour>|<endMinute>
    final en = enabled ? 1 : 0;
    return 'SET|$windowId|$en|$startHour|$startMinute|$endHour|$endMinute';
  }

  String formatTimeRange() {
    final sh = startHour.toString().padLeft(2, '0');
    final sm = startMinute.toString().padLeft(2, '0');
    final eh = endHour.toString().padLeft(2, '0');
    final em = endMinute.toString().padLeft(2, '0');
    return '$sh:$sm - $eh:$em';
  }
}

/// Parsed status and configuration reported directly by the ARU over BLE.
///
/// Example raw payload:
/// `id=ARU001;fw=1.0.0;configVersion=4;batteryVoltage=3.80;batteryPercent=52;sdFreePercent=94;rtc=1794144000;recordSec=10;playEnabled=1;playSec=10;playRep=2;playVol=80`
class AruBleStatus {
  const AruBleStatus({
    required this.id,
    this.hardwareUid,
    this.loraAddress,
    this.organizationId,
    this.networkId,
    this.baseId,
    this.hardwareErrors,
    this.filterEnabled,
    this.filterHighPassHz,
    this.filterLowPassHz,
    this.filterGain,
    this.deviceState,
    this.firmwareVersion,
    this.configVersion,
    this.batteryVoltage,
    this.batteryPercent,
    this.sdFreePercent,
    this.sdCardMounted,
    this.rtcSeconds,
    this.latitude,
    this.longitude,
    this.gpsActive,
    this.recordSec,
    this.sampleRateHz,
    this.recordingEnabled,
    this.recordingState,
    this.playEnabled,
    this.playSec,
    this.playRep,
    this.playVol,
    this.playbackState,
    this.playbackFile,
    this.dutyWindows = const {},
    this.lastSyncedAt,
    this.rawResponse,
  });

  final String id;
  final String? hardwareUid;
  final int? loraAddress;
  final String? organizationId;
  final String? networkId;
  final String? baseId;
  final int? hardwareErrors;
  final bool? filterEnabled;
  final int? filterHighPassHz;
  final int? filterLowPassHz;
  final int? filterGain;
  final String? deviceState;
  final String? firmwareVersion;
  final int? configVersion;
  final double? batteryVoltage;
  final int? batteryPercent;
  final int? sdFreePercent;
  final bool? sdCardMounted;
  final int? rtcSeconds;
  final double? latitude;
  final double? longitude;
  final bool? gpsActive;
  final int? recordSec;
  final int? sampleRateHz;
  final bool? recordingEnabled;
  final bool? recordingState;
  final bool? playEnabled;
  final int? playSec;
  final int? playRep;
  final int? playVol;
  final bool? playbackState;
  final String? playbackFile;
  final Map<String, AruDutyWindow> dutyWindows;
  final DateTime? lastSyncedAt;
  final String? rawResponse;

  DateTime? get rtcDateTime {
    if (rtcSeconds == null || rtcSeconds! <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      rtcSeconds! * 1000,
      isUtc: true,
    ).toLocal();
  }

  AruBleStatus copyWith({
    String? id,
    String? hardwareUid,
    int? loraAddress,
    String? organizationId,
    String? networkId,
    String? baseId,
    int? hardwareErrors,
    bool? filterEnabled,
    int? filterHighPassHz,
    int? filterLowPassHz,
    int? filterGain,
    String? deviceState,
    String? firmwareVersion,
    int? configVersion,
    double? batteryVoltage,
    int? batteryPercent,
    int? sdFreePercent,
    bool? sdCardMounted,
    int? rtcSeconds,
    double? latitude,
    double? longitude,
    bool? gpsActive,
    int? recordSec,
    int? sampleRateHz,
    bool? recordingEnabled,
    bool? recordingState,
    bool? playEnabled,
    int? playSec,
    int? playRep,
    int? playVol,
    bool? playbackState,
    String? playbackFile,
    Map<String, AruDutyWindow>? dutyWindows,
    DateTime? lastSyncedAt,
    String? rawResponse,
  }) {
    return AruBleStatus(
      id: id ?? this.id,
      hardwareUid: hardwareUid ?? this.hardwareUid,
      loraAddress: loraAddress ?? this.loraAddress,
      organizationId: organizationId ?? this.organizationId,
      networkId: networkId ?? this.networkId,
      baseId: baseId ?? this.baseId,
      hardwareErrors: hardwareErrors ?? this.hardwareErrors,
      filterEnabled: filterEnabled ?? this.filterEnabled,
      filterHighPassHz: filterHighPassHz ?? this.filterHighPassHz,
      filterLowPassHz: filterLowPassHz ?? this.filterLowPassHz,
      filterGain: filterGain ?? this.filterGain,
      deviceState: deviceState ?? this.deviceState,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      configVersion: configVersion ?? this.configVersion,
      batteryVoltage: batteryVoltage ?? this.batteryVoltage,
      batteryPercent: batteryPercent ?? this.batteryPercent,
      sdFreePercent: sdFreePercent ?? this.sdFreePercent,
      sdCardMounted: sdCardMounted ?? this.sdCardMounted,
      rtcSeconds: rtcSeconds ?? this.rtcSeconds,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      gpsActive: gpsActive ?? this.gpsActive,
      recordSec: recordSec ?? this.recordSec,
      sampleRateHz: sampleRateHz ?? this.sampleRateHz,
      recordingEnabled: recordingEnabled ?? this.recordingEnabled,
      recordingState: recordingState ?? this.recordingState,
      playEnabled: playEnabled ?? this.playEnabled,
      playSec: playSec ?? this.playSec,
      playRep: playRep ?? this.playRep,
      playVol: playVol ?? this.playVol,
      playbackState: playbackState ?? this.playbackState,
      playbackFile: playbackFile ?? this.playbackFile,
      dutyWindows: dutyWindows ?? this.dutyWindows,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      rawResponse: rawResponse ?? this.rawResponse,
    );
  }

  /// Parses the semicolon-delimited key/value string from the ARU.
  factory AruBleStatus.fromJson(Map<String, dynamic> json) {
    final fields = <String, String>{};
    for (final entry in json.entries) {
      final value = entry.value;
      if (value is List && value.length >= 5) {
        fields[entry.key] = value.join(',');
      } else if (value is Map<String, dynamic>) {
        fields[entry.key] =
            '${value['enabled'] == true ? 1 : 0},${value['startHour'] ?? 0},'
            '${value['startMinute'] ?? 0},${value['endHour'] ?? 0},'
            '${value['endMinute'] ?? 0}';
      } else {
        fields[entry.key] = value.toString();
      }
    }
    return AruBleStatus.parse(
      fields.entries.map((entry) => '${entry.key}=${entry.value}').join(';'),
    );
  }

  /// Parses the semicolon-delimited key/value string from the ARU.
  factory AruBleStatus.parse(String raw) {
    final trimmedRaw = raw.trim();
    if (trimmedRaw.startsWith('{') && trimmedRaw.endsWith('}')) {
      try {
        final decoded = jsonDecode(trimmedRaw);
        if (decoded is Map<String, dynamic>) {
          return AruBleStatus.fromJson(decoded);
        }
      } catch (_) {
        // Fall through to the legacy key/value parser for malformed or
        // firmware-specific text payloads.
      }
    }
    final tokens = raw.split(';');
    final map = <String, String>{};

    for (final token in tokens) {
      final trimmed = token.trim();
      if (trimmed.isEmpty) continue;
      final eqIndex = trimmed.indexOf('=');
      if (eqIndex > 0) {
        final key = trimmed.substring(0, eqIndex).trim();
        final val = trimmed.substring(eqIndex + 1).trim();
        map[key] = val;
      }
    }

    final id = map['id'] ?? 'ARU001';
    final hardwareUid =
        map['hardwareUid'] ??
        map['hardwareUID'] ??
        map['hardware_uid'] ??
        map['uid'];
    final loraAddress = int.tryParse(map['loraAddress'] ?? map['la'] ?? '');
    final organizationId = map['organizationId'];
    final networkId = map['networkId'];
    final baseId = map['baseId'] ?? map['base_id'] ?? map['bid'];
    final hardwareErrors = int.tryParse(
      map['hardwareErrors'] ?? map['err'] ?? '',
    );
    final deviceState = map['state'] ?? map['provisioningState'] ?? map['st'];
    final fw = map['fw'];
    final configVersion = int.tryParse(map['configVersion'] ?? map['cv'] ?? '');
    final batteryVoltage = double.tryParse(
      map['batteryVoltage'] ?? map['bv'] ?? '',
    );
    final batteryPercent = int.tryParse(
      map['batteryPercent'] ?? map['bp'] ?? '',
    );
    final sdFreePercent = int.tryParse(map['sdFreePercent'] ?? map['sd'] ?? '');
    final rtcSeconds = int.tryParse(map['rtc'] ?? map['rtcTime'] ?? '');
    final latitude = double.tryParse(
      map['latitude'] ?? map['lat'] ?? map['lt'] ?? '',
    );
    final longitude = double.tryParse(
      map['longitude'] ?? map['lng'] ?? map['lon'] ?? map['ln'] ?? '',
    );
    final recordSec = int.tryParse(
      map['recordSec'] ??
          map['recordingDurationSec'] ??
          map['recordingDurationSeconds'] ??
          map['rSec'] ??
          '',
    );
    final sampleRateHz = int.tryParse(
      map['sampleRateHz'] ?? map['sampleRate'] ?? map['sr'] ?? '',
    );
    bool? parseBool(String? value) {
      if (value == null) return null;
      return value == '1' ||
          value.toLowerCase() == 'true' ||
          value.toLowerCase() == 'enabled';
    }

    final recordingEnabled = parseBool(map['recordingEnabled']);
    final recordingState = parseBool(map['recordingState'] ?? map['rs']);
    final gpsActive = parseBool(map['gpsActive'] ?? map['gps'] ?? map['ga']);
    final sdCardMounted = parseBool(map['sdCardMounted'] ?? map['sdm']);
    final playEnabled = parseBool(
      map['playEnabled'] ??
          map['playbackEnabled'] ??
          map['pEn'] ??
          map['playbackState'],
    );
    final playbackState = parseBool(map['playbackState'] ?? map['ps']);
    final playSec = int.tryParse(
      map['playSec'] ??
          map['playbackDurationSec'] ??
          map['playbackDurationSeconds'] ??
          map['pSec'] ??
          '',
    );
    final playRep = int.tryParse(
      map['playRep'] ??
          map['playbackRep'] ??
          map['playbackRepetitions'] ??
          map['pRep'] ??
          '',
    );
    final playVol = int.tryParse(
      map['playVol'] ?? map['playbackVolume'] ?? map['pVol'] ?? '',
    );
    final playbackFile = map['playbackFile'] ?? map['playFile'] ?? map['pFile'];
    final filterEnabled = parseBool(map['filterEnabled'] ?? map['fEn']);
    final filterHighPassHz = int.tryParse(
      map['filterHighPassHz'] ?? map['highPassHz'] ?? map['hp'] ?? '',
    );
    final filterLowPassHz = int.tryParse(
      map['filterLowPassHz'] ?? map['lowPassHz'] ?? map['lp'] ?? '',
    );
    final filterGain = int.tryParse(
      map['filterGain'] ?? map['gainMultiplier'] ?? map['gn'] ?? '',
    );

    // Parse any duty windows present in the status if reported
    final duty = <String, AruDutyWindow>{};
    for (final dKey in ['D1', 'D2', 'D3']) {
      if (map[dKey] != null) {
        final parts = map[dKey]!.split(',');
        if (parts.length >= 5) {
          duty[dKey] = AruDutyWindow(
            enabled: parts[0] == '1',
            startHour: int.tryParse(parts[1]) ?? 0,
            startMinute: int.tryParse(parts[2]) ?? 0,
            endHour: int.tryParse(parts[3]) ?? 0,
            endMinute: int.tryParse(parts[4]) ?? 0,
          );
        }
      }
    }

    return AruBleStatus(
      id: id,
      hardwareUid: hardwareUid,
      loraAddress: loraAddress,
      organizationId: organizationId,
      networkId: networkId,
      baseId: baseId,
      hardwareErrors: hardwareErrors,
      filterEnabled: filterEnabled,
      filterHighPassHz: filterHighPassHz,
      filterLowPassHz: filterLowPassHz,
      filterGain: filterGain,
      deviceState: deviceState,
      firmwareVersion: fw,
      configVersion: configVersion,
      batteryVoltage: batteryVoltage,
      batteryPercent: batteryPercent,
      sdFreePercent: sdFreePercent,
      sdCardMounted: sdCardMounted,
      rtcSeconds: rtcSeconds,
      latitude: latitude,
      longitude: longitude,
      gpsActive: gpsActive,
      recordSec: recordSec,
      sampleRateHz: sampleRateHz,
      recordingEnabled: recordingEnabled,
      recordingState: recordingState,
      playEnabled: playEnabled,
      playSec: playSec,
      playRep: playRep,
      playVol: playVol,
      playbackState: playbackState,
      playbackFile: playbackFile,
      dutyWindows: duty,
      lastSyncedAt: DateTime.now(),
      rawResponse: raw,
    );
  }
}
