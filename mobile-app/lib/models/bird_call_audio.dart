import '../core/utils/formatters.dart';
import 'recording_config.dart';

/// Whether the ARU can actually see a bird-call file on its own SD card.
///
/// Selecting a file on the phone never makes it available on the device, so
/// this is tracked explicitly and shown in the library and the player.
enum BirdCallAvailability { onAru, notOnAru, unknown }

extension BirdCallAvailabilityLabel on BirdCallAvailability {
  String get label => switch (this) {
    BirdCallAvailability.onAru => 'On ARU SD card',
    BirdCallAvailability.notOnAru => 'Not on ARU',
    BirdCallAvailability.unknown => 'Availability unknown',
  };

  bool get isPlayable => this == BirdCallAvailability.onAru;
}

/// An entry of the bird-call library used for ARU speaker playback.
class BirdCallAudio {
  const BirdCallAudio({
    required this.id,
    required this.fileName,
    required this.speciesName,
    required this.durationSeconds,
    required this.sizeBytes,
    this.container = AudioContainer.wav,
    this.availability = BirdCallAvailability.unknown,
    this.isBundledPreview = false,
    this.isDemo = false,
  });

  final String id;
  final String fileName;

  /// Species metadata. Null when the file has no metadata sidecar.
  final String? speciesName;

  final int durationSeconds;
  final int sizeBytes;
  final AudioContainer container;
  final BirdCallAvailability availability;

  /// True when a preview asset ships inside the app bundle.
  final bool isBundledPreview;
  final bool isDemo;

  String get displayName => speciesName == null || speciesName!.isEmpty
      ? fileName
      : '$speciesName – $fileName';

  String get durationLabel => Formatters.clock(durationSeconds);

  String get sizeLabel => Formatters.bytes(sizeBytes);

  bool get canPreviewLocally => isBundledPreview;

  BirdCallAudio copyWith({
    String? id,
    String? fileName,
    String? speciesName,
    int? durationSeconds,
    int? sizeBytes,
    AudioContainer? container,
    BirdCallAvailability? availability,
    bool? isBundledPreview,
    bool? isDemo,
  }) {
    return BirdCallAudio(
      id: id ?? this.id,
      fileName: fileName ?? this.fileName,
      speciesName: speciesName ?? this.speciesName,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      container: container ?? this.container,
      availability: availability ?? this.availability,
      isBundledPreview: isBundledPreview ?? this.isBundledPreview,
      isDemo: isDemo ?? this.isDemo,
    );
  }
}
