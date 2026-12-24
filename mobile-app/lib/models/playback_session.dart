import 'bird_call_audio.dart';

/// Lifecycle of a bird-call playback request sent to an ARU.
///
/// Sending a command is never treated as proof that audio is playing: only
/// [acknowledged]/[playing] confirm the device acted on it, and [unsupported]
/// marks features the current firmware does not implement.
enum PlaybackCommandState {
  idle,
  sending,
  acknowledged,
  playing,
  completed,
  failed,
  unsupported,
}

extension PlaybackCommandStateLabel on PlaybackCommandState {
  String get label => switch (this) {
    PlaybackCommandState.idle => 'Ready',
    PlaybackCommandState.sending => 'Sending command',
    PlaybackCommandState.acknowledged => 'Command acknowledged',
    PlaybackCommandState.playing => 'Playing on ARU',
    PlaybackCommandState.completed => 'Playback completed',
    PlaybackCommandState.failed => 'Playback failed',
    PlaybackCommandState.unsupported => 'Not supported by firmware',
  };

  bool get isBusy =>
      this == PlaybackCommandState.sending ||
      this == PlaybackCommandState.acknowledged ||
      this == PlaybackCommandState.playing;

  bool get isTerminal =>
      this == PlaybackCommandState.completed ||
      this == PlaybackCommandState.failed ||
      this == PlaybackCommandState.unsupported;
}

/// One playback attempt for a specific ARU and audio file.
class PlaybackSession {
  const PlaybackSession({
    required this.aruId,
    required this.audio,
    required this.state,
    this.requestedDurationSeconds,
    this.volumePercent = 70,
    this.sentAt,
    this.message,
  });

  final String aruId;
  final BirdCallAudio audio;
  final PlaybackCommandState state;
  final int? requestedDurationSeconds;

  /// Between 0 and 100, clamped to the firmware's supported range.
  final int volumePercent;

  final DateTime? sentAt;

  /// Human readable detail for the current state (error text, firmware note).
  final String? message;

  /// Playback volume the firmware accepts.
  static const minVolume = 10;
  static const maxVolume = 100;

  /// Durations offered by the firmware, in seconds.
  static const supportedDurations = [10, 30, 60, 120, 300];

  PlaybackSession copyWith({
    String? aruId,
    BirdCallAudio? audio,
    PlaybackCommandState? state,
    int? requestedDurationSeconds,
    int? volumePercent,
    DateTime? sentAt,
    String? message,
  }) {
    return PlaybackSession(
      aruId: aruId ?? this.aruId,
      audio: audio ?? this.audio,
      state: state ?? this.state,
      requestedDurationSeconds:
          requestedDurationSeconds ?? this.requestedDurationSeconds,
      volumePercent: volumePercent ?? this.volumePercent,
      sentAt: sentAt ?? this.sentAt,
      message: message ?? this.message,
    );
  }
}
