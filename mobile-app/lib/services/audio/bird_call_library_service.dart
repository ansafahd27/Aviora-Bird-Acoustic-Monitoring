import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import '../../data/demo_media.dart';
import '../../models/bird_call_audio.dart';

/// Manages bird-call audio library browsing, search/filter, and local phone preview playback.
class BirdCallLibraryService {
  BirdCallLibraryService({AudioPlayer? audioPlayer})
      : _player = audioPlayer ?? AudioPlayer() {
    _playerStateSubscription = _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _playingId = null;
        _previewProgressStreamController.add(0.0);
        _previewStateStreamController.add(false);
      } else {
        _previewStateStreamController.add(state.playing);
      }
    });

    _positionSubscription = _player.positionStream.listen((pos) {
      final duration = _player.duration;
      if (duration != null && duration.inMilliseconds > 0) {
        final progress = pos.inMilliseconds / duration.inMilliseconds;
        _previewProgressStreamController.add(progress.clamp(0.0, 1.0));
      }
    });
  }

  final AudioPlayer _player;
  late final StreamSubscription<PlayerState> _playerStateSubscription;
  late final StreamSubscription<Duration> _positionSubscription;

  final _previewStateStreamController = StreamController<bool>.broadcast();
  final _previewProgressStreamController = StreamController<double>.broadcast();

  String? _playingId;

  Stream<bool> get isPreviewPlaying => _previewStateStreamController.stream;
  Stream<double> get previewProgress => _previewProgressStreamController.stream;
  String? get playingAudioId => _playingId;

  /// Loads available bird-call audio items.
  Future<List<BirdCallAudio>> getBirdCalls() async {
    return DemoMedia.birdCallLibrary();
  }

  /// Preview audio locally on phone.
  Future<void> previewOnPhone(BirdCallAudio audio) async {
    try {
      if (_playingId == audio.id && _player.playing) {
        await pausePreview();
        return;
      }

      _playingId = audio.id;
      // Play synthetic demo audio bundle asset or fallback
      await _player.setAsset('assets/audio/bird_review_synthetic_demo.wav');
      await _player.play();
    } catch (e) {
      debugPrint('BirdCallLibraryService preview error: ');
      _playingId = null;
      _previewStateStreamController.add(false);
    }
  }

  Future<void> pausePreview() async {
    await _player.pause();
    _playingId = null;
    _previewStateStreamController.add(false);
  }

  Future<void> stopPreview() async {
    await _player.stop();
    _playingId = null;
    _previewStateStreamController.add(false);
    _previewProgressStreamController.add(0.0);
  }

  void dispose() {
    _playerStateSubscription.cancel();
    _positionSubscription.cancel();
    _previewStateStreamController.close();
    _previewProgressStreamController.close();
    _player.dispose();
  }
}
