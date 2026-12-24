/// High level operating state reported (or inferred) for an ARU.
///
/// The firmware currently only reports a coarse state code over the Base
/// Station uplink, so anything that cannot be derived is reported as
/// [unknown] rather than guessed.
enum OperatingState {
  recording,
  idle,
  scheduled,
  sleeping,
  error,
  offline,
  unknown,
}

extension OperatingStateLabel on OperatingState {
  String get label => switch (this) {
    OperatingState.recording => 'Recording',
    OperatingState.idle => 'Idle',
    OperatingState.scheduled => 'Scheduled',
    OperatingState.sleeping => 'Sleeping',
    OperatingState.error => 'Error',
    OperatingState.offline => 'Offline',
    OperatingState.unknown => 'Unknown',
  };

  /// True when the device is powered and reachable.
  bool get isActive =>
      this != OperatingState.offline && this != OperatingState.unknown;
}
