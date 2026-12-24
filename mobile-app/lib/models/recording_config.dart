import '../core/utils/formatters.dart';

/// Audio container written by the ARU firmware. WAV is the only format the
/// current firmware produces, and recordings must never be silently
/// transcoded.
enum AudioContainer { wav }

extension AudioContainerLabel on AudioContainer {
  String get label => switch (this) {
    AudioContainer.wav => 'WAV',
  };

  String get fileExtension => '.wav';
}

/// Recording quality presets exposed by the firmware.
enum RecordingPreset { low, medium, high }

extension RecordingPresetLabel on RecordingPreset {
  String get label => switch (this) {
    RecordingPreset.low => 'Compact',
    RecordingPreset.medium => 'Balanced',
    RecordingPreset.high => 'High fidelity',
  };

  String get description => switch (this) {
    RecordingPreset.low => 'Smallest files, suitable for presence checks.',
    RecordingPreset.medium => 'Balanced size and call clarity.',
    RecordingPreset.high => 'Largest files, best for species identification.',
  };
}

/// Recording configuration pushed to an ARU.
class RecordingConfig {
  const RecordingConfig({
    required this.enabled,
    required this.durationSeconds,
    required this.intervalSeconds,
    required this.sampleRateHz,
    this.container = AudioContainer.wav,
    this.preset = RecordingPreset.medium,
    this.isDemo = false,
  });

  final bool enabled;

  /// Length of a single recording clip.
  final int durationSeconds;

  /// Silence between clips.
  final int intervalSeconds;

  final int sampleRateHz;
  final AudioContainer container;
  final RecordingPreset preset;
  final bool isDemo;

  /// Values the firmware accepts. Anything outside these lists must not be
  /// exposed in the UI.
  static const supportedDurations = [10, 20, 30, 60];
  static const supportedIntervals = [0, 30, 60, 300, 900, 1800];

  /// Includes low-bandwidth monitoring, scientific 21.5/22.05 kHz profiles,
  /// and common high-fidelity recording standards.
  static const supportedSampleRates = [16000, 32000, 44100, 48000];

  /// Approximate bytes per second for the current settings (mono, 16-bit PCM).
  static const bytesPerSample = 2;
  static const channels = 1;

  int get bytesPerSecond => sampleRateHz * bytesPerSample * channels;

  int get bytesPerRecording => bytesPerSecond * durationSeconds;

  /// Clips per hour implied by duration + interval.
  double get clipsPerHour => durationSeconds + intervalSeconds <= 0
      ? 0
      : 3600 / (durationSeconds + intervalSeconds);

  /// Estimated storage consumed per hour of operation.
  int get bytesPerHour => (clipsPerHour * bytesPerRecording).round();

  String get durationLabel => Formatters.compactDuration(durationSeconds);

  String get intervalLabel => intervalSeconds == 0
      ? 'Continuous'
      : Formatters.compactDuration(intervalSeconds);

  String get sampleRateLabel =>
      '${(sampleRateHz / 1000).toStringAsFixed(1)} kHz';

  String get summary =>
      '$durationLabel clips · $intervalLabel gap · $sampleRateLabel ${container.label}';

  bool hasSameSettingsAs(RecordingConfig other) =>
      enabled == other.enabled &&
      durationSeconds == other.durationSeconds &&
      intervalSeconds == other.intervalSeconds &&
      sampleRateHz == other.sampleRateHz &&
      container == other.container &&
      preset == other.preset;

  RecordingConfig copyWith({
    bool? enabled,
    int? durationSeconds,
    int? intervalSeconds,
    int? sampleRateHz,
    AudioContainer? container,
    RecordingPreset? preset,
    bool? isDemo,
  }) {
    return RecordingConfig(
      enabled: enabled ?? this.enabled,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      intervalSeconds: intervalSeconds ?? this.intervalSeconds,
      sampleRateHz: sampleRateHz ?? this.sampleRateHz,
      container: container ?? this.container,
      preset: preset ?? this.preset,
      isDemo: isDemo ?? this.isDemo,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'durationSeconds': durationSeconds,
    'intervalSeconds': intervalSeconds,
    'sampleRateHz': sampleRateHz,
    'container': container.name,
    'preset': preset.name,
  };

  factory RecordingConfig.fromJson(Map<String, dynamic> json) {
    return RecordingConfig(
      enabled: json['enabled'] as bool? ?? true,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 60,
      intervalSeconds: (json['intervalSeconds'] as num?)?.toInt() ?? 0,
      sampleRateHz: (json['sampleRateHz'] as num?)?.toInt() ?? 32000,
      container: AudioContainer.values.firstWhere(
        (value) => value.name == json['container'],
        orElse: () => AudioContainer.wav,
      ),
      preset: RecordingPreset.values.firstWhere(
        (value) => value.name == json['preset'],
        orElse: () => RecordingPreset.medium,
      ),
    );
  }

  static const defaults = RecordingConfig(
    enabled: true,
    durationSeconds: 60,
    intervalSeconds: 0,
    sampleRateHz: 32000,
  );
}
