import 'dart:convert';

import '../core/utils/map_utils.dart';
import 'aru_ble_status.dart';
import 'recording_config.dart';

class AruDutyConfiguration {
  const AruDutyConfiguration({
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

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'startHour': startHour,
    'startMinute': startMinute,
    'endHour': endHour,
    'endMinute': endMinute,
  };
}

class AruConfiguration {
  const AruConfiguration({
    required this.recordingEnabled,
    required this.recordingDurationSeconds,
    required this.recordingIntervalSeconds,
    required this.sampleRateHz,
    required this.playbackEnabled,
    required this.playbackDurationSeconds,
    required this.playbackRepetitions,
    required this.playbackVolume,
    required this.dutyWindows,
    this.filterEnabled = false,
    this.highPassHz = 0,
    this.lowPassHz = 0,
    this.gainMultiplier = 1,
    this.configVersion = 1,
    this.configId,
    this.configHash,
    this.updatedAt,
    this.effectiveAt,
  });

  final bool recordingEnabled;
  final int recordingDurationSeconds;
  final int recordingIntervalSeconds;
  final int sampleRateHz;
  final bool playbackEnabled;
  final int playbackDurationSeconds;
  final int playbackRepetitions;
  final int playbackVolume;
  final Map<String, AruDutyConfiguration> dutyWindows;

  // Digital Audio Filter (Cascaded IIR Butterworth band-pass on ARU)
  final bool filterEnabled;
  final int highPassHz;
  final int lowPassHz;
  final int gainMultiplier; // 1, 2, or 4

  // Configuration Versioning
  final int configVersion;
  final String? configId;
  final String? configHash;
  final int? updatedAt;
  final int? effectiveAt;

  static AruConfiguration defaults() => AruConfiguration(
    recordingEnabled: true,
    recordingDurationSeconds: RecordingConfig.defaults.durationSeconds,
    recordingIntervalSeconds: RecordingConfig.defaults.intervalSeconds,
    sampleRateHz: RecordingConfig.defaults.sampleRateHz,
    playbackEnabled: false,
    playbackDurationSeconds: 10,
    playbackRepetitions: 2,
    playbackVolume: 80,
    dutyWindows: {
      'D1': const AruDutyConfiguration(
        enabled: false,
        startHour: 17,
        startMinute: 0,
        endHour: 22,
        endMinute: 0,
      ),
      'D2': const AruDutyConfiguration(
        enabled: false,
        startHour: 3,
        startMinute: 0,
        endHour: 5,
        endMinute: 0,
      ),
      'D3': const AruDutyConfiguration(
        enabled: false,
        startHour: 8,
        startMinute: 0,
        endHour: 11,
        endMinute: 0,
      ),
    },
  );

  AruConfiguration copyWith({
    bool? recordingEnabled,
    int? recordingDurationSeconds,
    int? recordingIntervalSeconds,
    int? sampleRateHz,
    bool? playbackEnabled,
    int? playbackDurationSeconds,
    int? playbackRepetitions,
    int? playbackVolume,
    Map<String, AruDutyConfiguration>? dutyWindows,
    bool? filterEnabled,
    int? highPassHz,
    int? lowPassHz,
    int? gainMultiplier,
    int? configVersion,
    String? configId,
    String? configHash,
    int? updatedAt,
    int? effectiveAt,
  }) => AruConfiguration(
    recordingEnabled: recordingEnabled ?? this.recordingEnabled,
    recordingDurationSeconds:
        recordingDurationSeconds ?? this.recordingDurationSeconds,
    recordingIntervalSeconds:
        recordingIntervalSeconds ?? this.recordingIntervalSeconds,
    sampleRateHz: sampleRateHz ?? this.sampleRateHz,
    playbackEnabled: playbackEnabled ?? this.playbackEnabled,
    playbackDurationSeconds:
        playbackDurationSeconds ?? this.playbackDurationSeconds,
    playbackRepetitions: playbackRepetitions ?? this.playbackRepetitions,
    playbackVolume: playbackVolume ?? this.playbackVolume,
    dutyWindows: dutyWindows ?? this.dutyWindows,
    filterEnabled: filterEnabled ?? this.filterEnabled,
    highPassHz: highPassHz ?? this.highPassHz,
    lowPassHz: lowPassHz ?? this.lowPassHz,
    gainMultiplier: gainMultiplier ?? this.gainMultiplier,
    configVersion: configVersion ?? this.configVersion,
    configId: configId ?? this.configId,
    configHash: configHash ?? this.configHash,
    updatedAt: updatedAt ?? this.updatedAt,
    effectiveAt: effectiveAt ?? this.effectiveAt,
  );

  Map<String, dynamic> toJson() => {
    'configVersion': configVersion,
    if (configId != null) 'configId': configId,
    if (configHash != null) 'configHash': configHash,
    if (updatedAt != null) 'updatedAt': updatedAt,
    if (effectiveAt != null) 'effectiveAt': effectiveAt,
    'recording': {
      'enabled': recordingEnabled,
      'durationSeconds': recordingDurationSeconds,
      'intervalSeconds': recordingIntervalSeconds,
      'sampleRateHz': sampleRateHz,
    },
    'playback': {
      'enabled': playbackEnabled,
      'durationSeconds': playbackDurationSeconds,
      'repetitions': playbackRepetitions,
      'volume': playbackVolume,
    },
    'filter': {
      'enabled': filterEnabled,
      'highPassHz': highPassHz,
      'lowPassHz': lowPassHz,
      'gainMultiplier': gainMultiplier,
    },
    'dutyWindows': dutyWindows.map(
      (key, value) => MapEntry(key, value.toJson()),
    ),
  };

  String toPayload() => jsonEncode(toJson());

  /// Creates an [AruConfiguration] from a dynamic map (e.g. Firebase RTDB or JSON).
  factory AruConfiguration.fromJson(dynamic raw) {
    final json = normalizeMap(raw);
    final defaults = AruConfiguration.defaults();
    if (json.isEmpty) return defaults;

    final recording = normalizeMap(json['recording']);
    final playback = normalizeMap(json['playback']);
    final filter = normalizeMap(json['filter']);
    final dutyRaw = normalizeMap(json['dutyWindows']);

    final windows = Map<String, AruDutyConfiguration>.from(
      defaults.dutyWindows,
    );
    for (final key in windows.keys) {
      final entry = normalizeMap(dutyRaw[key]);
      if (entry.isNotEmpty) {
        windows[key] = AruDutyConfiguration(
          enabled: entry['enabled'] == true,
          startHour: _asInt(entry['startHour'], windows[key]!.startHour),
          startMinute: _asInt(entry['startMinute'], windows[key]!.startMinute),
          endHour: _asInt(entry['endHour'], windows[key]!.endHour),
          endMinute: _asInt(entry['endMinute'], windows[key]!.endMinute),
        );
      }
    }

    return defaults.copyWith(
      recordingEnabled: recording['enabled'] is bool
          ? recording['enabled'] as bool
          : defaults.recordingEnabled,
      recordingDurationSeconds: _asInt(
        recording['durationSeconds'],
        defaults.recordingDurationSeconds,
      ),
      recordingIntervalSeconds: _asInt(
        recording['intervalSeconds'],
        defaults.recordingIntervalSeconds,
      ),
      sampleRateHz: _supportedSampleRate(
        _asInt(recording['sampleRateHz'], defaults.sampleRateHz),
      ),
      playbackEnabled: playback['enabled'] is bool
          ? playback['enabled'] as bool
          : defaults.playbackEnabled,
      playbackDurationSeconds: _asInt(
        playback['durationSeconds'],
        defaults.playbackDurationSeconds,
      ),
      playbackRepetitions: _asInt(
        playback['repetitions'],
        defaults.playbackRepetitions,
      ),
      playbackVolume: _asInt(playback['volume'], defaults.playbackVolume),
      filterEnabled: filter['enabled'] is bool
          ? filter['enabled'] as bool
          : defaults.filterEnabled,
      highPassHz: _asInt(filter['highPassHz'], defaults.highPassHz),
      lowPassHz: _asInt(filter['lowPassHz'], defaults.lowPassHz),
      gainMultiplier: _asInt(filter['gainMultiplier'], defaults.gainMultiplier),
      configVersion: _asInt(json['configVersion'], defaults.configVersion),
      configId: json['configId']?.toString(),
      configHash: json['configHash']?.toString(),
      updatedAt: json['updatedAt'] != null
          ? _asInt(json['updatedAt'], 0)
          : null,
      effectiveAt: json['effectiveAt'] != null
          ? _asInt(json['effectiveAt'], 0)
          : null,
      dutyWindows: windows,
    );
  }

  /// Creates an [AruConfiguration] from an [AruBleStatus] snapshot.
  factory AruConfiguration.fromStatus(AruBleStatus? status) {
    final defaults = AruConfiguration.defaults();
    if (status == null) return defaults;
    final windows = Map<String, AruDutyConfiguration>.from(
      defaults.dutyWindows,
    );
    for (final entry in status.dutyWindows.entries) {
      final value = entry.value;
      windows[entry.key] = AruDutyConfiguration(
        enabled: value.enabled,
        startHour: value.startHour,
        startMinute: value.startMinute,
        endHour: value.endHour,
        endMinute: value.endMinute,
      );
    }
    return defaults.copyWith(
      recordingEnabled: status.recordingEnabled,
      recordingDurationSeconds: status.recordSec,
      sampleRateHz:
          status.sampleRateHz != null &&
              RecordingConfig.supportedSampleRates.contains(status.sampleRateHz)
          ? status.sampleRateHz!
          : defaults.sampleRateHz,
      playbackEnabled: status.playEnabled,
      playbackDurationSeconds: status.playSec,
      playbackRepetitions: status.playRep,
      playbackVolume: status.playVol,
      filterEnabled: status.filterEnabled ?? false,
      highPassHz: status.filterHighPassHz ?? 0,
      lowPassHz: status.filterLowPassHz ?? 0,
      gainMultiplier: status.filterGain ?? 1,
      dutyWindows: windows,
    );
  }

  static int _asInt(dynamic value, int fallback) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  static int _supportedSampleRate(int value) =>
      RecordingConfig.supportedSampleRates.contains(value)
      ? value
      : RecordingConfig.defaults.sampleRateHz;
}

class ConfigurationValidator {
  static List<String> validate(AruConfiguration configuration) {
    final errors = <String>[];
    if (configuration.recordingDurationSeconds < 1 ||
        configuration.recordingDurationSeconds > 3600) {
      errors.add('Recording duration must be between 1 and 3600 seconds.');
    }
    if (!RecordingConfig.supportedIntervals.contains(
      configuration.recordingIntervalSeconds,
    )) {
      errors.add('Choose a supported interval between recordings.');
    }
    if (!RecordingConfig.supportedSampleRates.contains(
      configuration.sampleRateHz,
    )) {
      errors.add('Choose a supported sample rate.');
    }
    if (configuration.playbackDurationSeconds < 0 ||
        configuration.playbackDurationSeconds > 3600) {
      errors.add('Playback duration must be between 0 and 3600 seconds.');
    }
    if (configuration.playbackRepetitions < 0 ||
        configuration.playbackRepetitions > 10) {
      errors.add('Playback repetitions must be between 0 and 10.');
    }
    if (configuration.playbackVolume < 0 ||
        configuration.playbackVolume > 100) {
      errors.add('Playback volume must be between 0 and 100%.');
    }
    if (configuration.filterEnabled) {
      final nyquist = configuration.sampleRateHz / 2;
      if (configuration.highPassHz <= 0) {
        errors.add('High-pass cutoff must be greater than 0 Hz.');
      }
      if (configuration.lowPassHz <= configuration.highPassHz) {
        errors.add(
          'Low-pass cutoff (${configuration.lowPassHz} Hz) must be greater than high-pass cutoff (${configuration.highPassHz} Hz).',
        );
      }
      if (configuration.lowPassHz >= nyquist) {
        errors.add(
          'Low-pass cutoff (${configuration.lowPassHz} Hz) must be below Nyquist frequency (${nyquist.toInt()} Hz) for ${configuration.sampleRateHz} Hz sample rate.',
        );
      }
    }
    if (!const [1, 2, 4].contains(configuration.gainMultiplier)) {
      errors.add('Filter gain multiplier must be 1x, 2x, or 4x.');
    }
    for (final entry in configuration.dutyWindows.entries) {
      final window = entry.value;
      if (window.startHour < 0 ||
          window.startHour > 23 ||
          window.endHour < 0 ||
          window.endHour > 23 ||
          window.startMinute < 0 ||
          window.startMinute > 59 ||
          window.endMinute < 0 ||
          window.endMinute > 59) {
        errors.add('${entry.key} contains an invalid time.');
      }
    }
    return errors;
  }
}
