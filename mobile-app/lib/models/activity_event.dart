/// Kinds of event surfaced in the dashboard activity feed.
enum ActivityEventType {
  aruConnected,
  aruDisconnected,
  recordingCompleted,
  recordingUploaded,
  batteryWarning,
  communicationLost,
  configApplied,
  speakerTest,
  playbackSent,
}

extension ActivityEventTypeStyle on ActivityEventType {
  String get label => switch (this) {
    ActivityEventType.aruConnected => 'ARU connected',
    ActivityEventType.aruDisconnected => 'ARU disconnected',
    ActivityEventType.recordingCompleted => 'Recording completed',
    ActivityEventType.recordingUploaded => 'Recording uploaded',
    ActivityEventType.batteryWarning => 'Battery warning',
    ActivityEventType.communicationLost => 'Communication lost',
    ActivityEventType.configApplied => 'Configuration applied',
    ActivityEventType.speakerTest => 'Speaker tested',
    ActivityEventType.playbackSent => 'Bird-call command sent',
  };

  /// True for events the operator probably needs to act on.
  bool get isAlert =>
      this == ActivityEventType.batteryWarning ||
      this == ActivityEventType.communicationLost;
}

/// A single entry in the recent-activity feed.
class ActivityEvent {
  const ActivityEvent({
    required this.type,
    required this.message,
    required this.timestamp,
    this.deviceId,
    this.deviceName,
    this.isDemo = false,
  });

  final ActivityEventType type;
  final String message;
  final DateTime timestamp;
  final String? deviceId;
  final String? deviceName;

  /// True when the entry was generated from the bundled demo dataset.
  final bool isDemo;

  bool get isAlert => type.isAlert;
}
