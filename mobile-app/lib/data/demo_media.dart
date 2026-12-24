import '../models/activity_event.dart';
import '../models/aru_recording.dart';
import '../models/bird_call_audio.dart';
import '../models/recording_config.dart';

/// Bundled demo media: SD-card recordings, cloud recordings, the bird-call
/// library and the recent-activity feed.
class DemoMedia {
  const DemoMedia._();

  static const mb = 1024 * 1024;

  // ---------------------------------------------------------------------------
  // SD-card recordings (as they would be listed by the ARU)
  // ---------------------------------------------------------------------------

  static List<AruRecording> sdRecordings(String aruId) {
    final base = DateTime.now().subtract(const Duration(hours: 3));
    final samples = <({int minutesAgo, int seconds, int sizeMb})>[
      (minutesAgo: 8, seconds: 60, sizeMb: 3),
      (minutesAgo: 39, seconds: 60, sizeMb: 3),
      (minutesAgo: 74, seconds: 60, sizeMb: 3),
      (minutesAgo: 141, seconds: 60, sizeMb: 3),
      (minutesAgo: 176, seconds: 60, sizeMb: 3),
      (minutesAgo: 212, seconds: 120, sizeMb: 7),
      (minutesAgo: 268, seconds: 60, sizeMb: 3),
    ];

    return samples.map((sample) {
      final recordedAt = base.subtract(Duration(minutes: sample.minutesAgo));
      return AruRecording(
        fileName: _fileName(aruId, recordedAt),
        aruId: aruId,
        recordedAt: recordedAt,
        durationSeconds: sample.seconds,
        sizeBytes: sample.sizeMb * mb,
        uploadStatus: UploadStatus.notUploaded,
        source: RecordingSource.sdCard,
        isDemo: true,
      );
    }).toList()..sort(AruRecording.newestFirst);
  }

  static String _fileName(String aruId, DateTime time) {
    final date = '${time.year}${_two(time.month)}${_two(time.day)}';
    final clock = '${_two(time.hour)}${_two(time.minute)}${_two(time.second)}';
    return '${aruId}_${date}_$clock.wav';
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  // ---------------------------------------------------------------------------
  // Cloud-backed recordings
  // ---------------------------------------------------------------------------

  static List<AruRecording> cloudRecordings() {
    final base = DateTime.now().subtract(const Duration(hours: 6));
    final samples = <({String aruId, int minutesAgo, int sizeMb})>[
      (aruId: 'ARU001', minutesAgo: 25, sizeMb: 3),
      (aruId: 'ARU001', minutesAgo: 95, sizeMb: 3),
      (aruId: 'ARU003', minutesAgo: 140, sizeMb: 6),
      (aruId: 'ARU003', minutesAgo: 310, sizeMb: 6),
      (aruId: 'ARU002', minutesAgo: 420, sizeMb: 3),
    ];

    return samples.map((sample) {
      final recordedAt = base.subtract(Duration(minutes: sample.minutesAgo));
      return AruRecording(
        fileName: _fileName(sample.aruId, recordedAt),
        aruId: sample.aruId,
        recordedAt: recordedAt,
        durationSeconds: 60,
        sizeBytes: sample.sizeMb * mb,
        uploadStatus: UploadStatus.uploaded,
        source: RecordingSource.cloud,
        isDemo: true,
      );
    }).toList()..sort(AruRecording.newestFirst);
  }

  // ---------------------------------------------------------------------------
  // Bird-call library
  // ---------------------------------------------------------------------------

  /// Illustrative library entries. Only the bundled preview asset is a real
  /// file; the rest represent audio the operator would sync to the ARU SD
  /// card once the firmware upload channel exists.
  static List<BirdCallAudio> birdCallLibrary() => const [
    BirdCallAudio(
      id: 'bc-01',
      fileName: 'Serendib Scops Owl – Call 01.wav',
      speciesName: 'Serendib Scops Owl',
      durationSeconds: 42,
      sizeBytes: 2688000,
      availability: BirdCallAvailability.onAru,
      isDemo: true,
    ),
    BirdCallAudio(
      id: 'bc-02',
      fileName: 'Serendib Scops Owl – Call 02.wav',
      speciesName: 'Serendib Scops Owl',
      durationSeconds: 36,
      sizeBytes: 2304000,
      availability: BirdCallAvailability.onAru,
      isDemo: true,
    ),
    BirdCallAudio(
      id: 'bc-03',
      fileName: 'Oriental Magpie Robin – Call 01.wav',
      speciesName: 'Oriental Magpie Robin',
      durationSeconds: 28,
      sizeBytes: 1792000,
      availability: BirdCallAvailability.notOnAru,
      isDemo: true,
    ),
    BirdCallAudio(
      id: 'bc-04',
      fileName: 'Common Tailorbird – Call 01.wav',
      speciesName: 'Common Tailorbird',
      durationSeconds: 19,
      sizeBytes: 1216000,
      availability: BirdCallAvailability.notOnAru,
      isDemo: true,
    ),
    BirdCallAudio(
      id: 'bc-05',
      fileName: 'Layard’s Parakeet – Flock 01.wav',
      speciesName: 'Layard’s Parakeet',
      durationSeconds: 51,
      sizeBytes: 3264000,
      availability: BirdCallAvailability.unknown,
      isDemo: true,
    ),
    BirdCallAudio(
      id: 'bc-06',
      fileName: 'Synthetic review sweep.wav',
      speciesName: null,
      durationSeconds: 114,
      sizeBytes: 7296000,
      availability: BirdCallAvailability.onAru,
      isBundledPreview: true,
      isDemo: true,
    ),
  ];

  // ---------------------------------------------------------------------------
  // Activity feed
  // ---------------------------------------------------------------------------

  static List<ActivityEvent> activity() {
    final now = DateTime.now();
    return [
      ActivityEvent(
        type: ActivityEventType.recordingCompleted,
        message: 'Recording completed on ARU001 · 60 s clip written to SD',
        timestamp: now.subtract(const Duration(minutes: 8)),
        deviceId: 'ARU001',
        deviceName: 'North Ridge · Canopy A',
        isDemo: true,
      ),
      ActivityEvent(
        type: ActivityEventType.batteryWarning,
        message: 'Battery below 20% on ARU002 — plan a replacement visit',
        timestamp: now.subtract(const Duration(minutes: 26)),
        deviceId: 'ARU002',
        deviceName: 'North Ridge · Ridge B',
        isDemo: true,
      ),
      ActivityEvent(
        type: ActivityEventType.recordingUploaded,
        message: '4 recordings synced from ARU003 to cloud storage',
        timestamp: now.subtract(const Duration(minutes: 54)),
        deviceId: 'ARU003',
        deviceName: 'Wetland · Hide 2 Pole',
        isDemo: true,
      ),
      ActivityEvent(
        type: ActivityEventType.configApplied,
        message: 'Duty cycle revision 4 applied on ARU001',
        timestamp: now.subtract(const Duration(hours: 2)),
        deviceId: 'ARU001',
        deviceName: 'North Ridge · Canopy A',
        isDemo: true,
      ),
      ActivityEvent(
        type: ActivityEventType.communicationLost,
        message: 'No heartbeat from ARU004 for 9 hours via North Ridge Gateway',
        timestamp: now.subtract(const Duration(hours: 9)),
        deviceId: 'ARU004',
        deviceName: 'North Ridge · Stream Edge',
        isDemo: true,
      ),
      ActivityEvent(
        type: ActivityEventType.communicationLost,
        message: 'Cloud Forest Relay offline — ARU005 unreachable',
        timestamp: now.subtract(const Duration(hours: 19)),
        deviceId: 'ARU005',
        deviceName: 'Cloud Forest · Ridge B',
        isDemo: true,
      ),
      ActivityEvent(
        type: ActivityEventType.aruConnected,
        message: 'ARU003 connected through Wetland Station',
        timestamp: now.subtract(const Duration(hours: 22)),
        deviceId: 'ARU003',
        deviceName: 'Wetland · Hide 2 Pole',
        isDemo: true,
      ),
    ];
  }

  static const audioContainer = AudioContainer.wav;
}
