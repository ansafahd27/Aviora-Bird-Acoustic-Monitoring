import 'dart:async';
import '../../models/bird_call_audio.dart';
import '../../models/playback_session.dart';

/// Service controlling remote Bird Call Playback through connected ARU speakers.
class AruPlaybackService {
  AruPlaybackService();

  final _sessionController = StreamController<PlaybackSession?>.broadcast();
  PlaybackSession? _currentSession;

  Stream<PlaybackSession?> get sessionStream => _sessionController.stream;
  PlaybackSession? get currentSession => _currentSession;

  /// Send play bird-call command to ARU.
  Future<void> startBirdCallPlayback({
    required String aruId,
    required BirdCallAudio audio,
    required int volume, // 0 - 100
    int? durationSeconds,
  }) async {
    // 1. Command Sending
    _currentSession = PlaybackSession(
      aruId: aruId,
      audio: audio,
      state: PlaybackCommandState.sending,
      volumePercent: volume,
      requestedDurationSeconds: durationSeconds ?? audio.durationSeconds,
      sentAt: DateTime.now(),
    );
    _sessionController.add(_currentSession);

    await Future.delayed(const Duration(milliseconds: 600));

    // 2. Command Acknowledged by ARU
    _currentSession = _currentSession?.copyWith(
      state: PlaybackCommandState.acknowledged,
    );
    _sessionController.add(_currentSession);

    await Future.delayed(const Duration(milliseconds: 400));

    // 3. Playing on ARU speaker
    _currentSession = _currentSession?.copyWith(
      state: PlaybackCommandState.playing,
    );
    _sessionController.add(_currentSession);
  }

  /// Send stop command to ARU.
  Future<void> stopPlayback({required String aruId}) async {
    _currentSession = _currentSession?.copyWith(
      state: PlaybackCommandState.completed,
    );
    _sessionController.add(_currentSession);
  }

  /// Start speaker tone test on ARU.
  Future<void> startSpeakerTest({
    required String aruId,
    required int frequencyHz,
    required int durationSeconds,
    required int volume,
  }) async {
    final toneAudio = BirdCallAudio(
      id: 'tone-$frequencyHz',
      fileName: '$frequencyHz Hz Calibration Tone.wav',
      speciesName: 'Diagnostic Tone ($frequencyHz Hz)',
      durationSeconds: durationSeconds,
      sizeBytes: 128000,
      isDemo: true,
    );

    _currentSession = PlaybackSession(
      aruId: aruId,
      audio: toneAudio,
      state: PlaybackCommandState.sending,
      volumePercent: volume,
      requestedDurationSeconds: durationSeconds,
      sentAt: DateTime.now(),
    );
    _sessionController.add(_currentSession);

    await Future.delayed(const Duration(milliseconds: 500));

    _currentSession = _currentSession?.copyWith(
      state: PlaybackCommandState.acknowledged,
    );
    _sessionController.add(_currentSession);

    await Future.delayed(const Duration(milliseconds: 400));

    _currentSession = _currentSession?.copyWith(
      state: PlaybackCommandState.playing,
    );
    _sessionController.add(_currentSession);
  }

  void dispose() {
    _sessionController.close();
  }
}
