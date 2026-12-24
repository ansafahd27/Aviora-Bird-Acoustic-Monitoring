/// Reporting state of the ARU recorder.
///
/// The firmware only reports a coarse state; [unknown] is shown when nothing
/// authoritative is available so the UI never claims a live recording.
enum RecordingState {
  recording,
  scheduled,
  idle,
  storageWarning,
  error,
  unknown,
}

extension RecordingStateLabel on RecordingState {
  String get label => switch (this) {
    RecordingState.recording => 'Recording',
    RecordingState.scheduled => 'Scheduled',
    RecordingState.idle => 'Idle',
    RecordingState.storageWarning => 'Storage warning',
    RecordingState.error => 'Error',
    RecordingState.unknown => 'Unavailable',
  };

  String get description => switch (this) {
    RecordingState.recording => 'The ARU is capturing audio right now.',
    RecordingState.scheduled => 'Waiting for the next duty-cycle window.',
    RecordingState.idle => 'Recorder is paused outside any window.',
    RecordingState.storageWarning =>
      'The SD card is nearly full or not mounted.',
    RecordingState.error => 'The recorder reported a fault.',
    RecordingState.unknown => 'No telemetry has been received yet.',
  };
}

/// Recording telemetry for one ARU.
class RecordingStatus {
  const RecordingStatus({
    required this.state,
    this.lastRecordingAt,
    this.lastRecordingDurationSeconds,
    this.totalRecordings,
    this.remainingStorageBytes,
    this.sdCardAvailable = true,
    this.isDemo = false,
  });

  final RecordingState state;
  final DateTime? lastRecordingAt;
  final int? lastRecordingDurationSeconds;
  final int? totalRecordings;
  final int? remainingStorageBytes;
  final bool sdCardAvailable;

  /// True when the numbers come from the bundled demo dataset.
  final bool isDemo;

  bool get isRecordingNow => state == RecordingState.recording;

  bool get hasStoragePressure =>
      state == RecordingState.storageWarning ||
      (remainingStorageBytes != null &&
          remainingStorageBytes! < 500 * 1024 * 1024);

  RecordingStatus copyWith({
    RecordingState? state,
    DateTime? lastRecordingAt,
    int? lastRecordingDurationSeconds,
    int? totalRecordings,
    int? remainingStorageBytes,
    bool? sdCardAvailable,
    bool? isDemo,
  }) {
    return RecordingStatus(
      state: state ?? this.state,
      lastRecordingAt: lastRecordingAt ?? this.lastRecordingAt,
      lastRecordingDurationSeconds:
          lastRecordingDurationSeconds ?? this.lastRecordingDurationSeconds,
      totalRecordings: totalRecordings ?? this.totalRecordings,
      remainingStorageBytes:
          remainingStorageBytes ?? this.remainingStorageBytes,
      sdCardAvailable: sdCardAvailable ?? this.sdCardAvailable,
      isDemo: isDemo ?? this.isDemo,
    );
  }

  static const unavailable = RecordingStatus(state: RecordingState.unknown);
}
