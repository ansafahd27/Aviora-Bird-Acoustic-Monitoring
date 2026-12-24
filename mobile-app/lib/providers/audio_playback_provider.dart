import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/bird_call_audio.dart';
import '../models/playback_session.dart';
import '../services/audio/aru_playback_service.dart';
import '../services/audio/bird_call_library_service.dart';

class AudioPlaybackProvider extends ChangeNotifier {
  AudioPlaybackProvider({
    BirdCallLibraryService? libraryService,
    AruPlaybackService? playbackService,
  })  : _libraryService = libraryService ?? BirdCallLibraryService(),
        _playbackService = playbackService ?? AruPlaybackService() {
    _previewPlayingSub = _libraryService.isPreviewPlaying.listen((playing) {
      _isPreviewPlaying = playing;
      notifyListeners();
    });

    _previewProgressSub = _libraryService.previewProgress.listen((progress) {
      _previewProgress = progress;
      notifyListeners();
    });

    _sessionSub = _playbackService.sessionStream.listen((session) {
      _currentSession = session;
      notifyListeners();
    });
  }

  final BirdCallLibraryService _libraryService;
  final AruPlaybackService _playbackService;

  StreamSubscription? _previewPlayingSub;
  StreamSubscription? _previewProgressSub;
  StreamSubscription? _sessionSub;

  List<BirdCallAudio> _library = [];
  BirdCallAudio? _selectedAudio;
  bool _isLoading = false;
  bool _isPreviewPlaying = false;
  double _previewProgress = 0.0;
  PlaybackSession? _currentSession;
  int _volume = 75; // 0-100 default

  List<BirdCallAudio> get library => _library;
  BirdCallAudio? get selectedAudio => _selectedAudio;
  bool get isLoading => _isLoading;
  bool get isPreviewPlaying => _isPreviewPlaying;
  double get previewProgress => _previewProgress;
  String? get playingAudioId => _libraryService.playingAudioId;
  PlaybackSession? get currentSession => _currentSession;
  int get volume => _volume;

  set volume(int val) {
    _volume = val.clamp(0, 100);
    notifyListeners();
  }

  Future<void> loadLibrary() async {
    _isLoading = true;
    notifyListeners();

    try {
      _library = await _libraryService.getBirdCalls();
      if (_selectedAudio == null && _library.isNotEmpty) {
        _selectedAudio = _library.first;
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void selectAudio(BirdCallAudio audio) {
    _selectedAudio = audio;
    notifyListeners();
  }

  Future<void> togglePhonePreview(BirdCallAudio audio) async {
    await _libraryService.previewOnPhone(audio);
  }

  Future<void> stopPhonePreview() async {
    await _libraryService.stopPreview();
  }

  Future<void> startAruPlayback(String aruId) async {
    if (_selectedAudio == null) return;
    await _playbackService.startBirdCallPlayback(
      aruId: aruId,
      audio: _selectedAudio!,
      volume: _volume,
    );
  }

  Future<void> stopAruPlayback(String aruId) async {
    await _playbackService.stopPlayback(aruId: aruId);
  }

  Future<void> startSpeakerTest({
    required String aruId,
    required int frequencyHz,
    required int durationSeconds,
  }) async {
    await _playbackService.startSpeakerTest(
      aruId: aruId,
      frequencyHz: frequencyHz,
      durationSeconds: durationSeconds,
      volume: _volume,
    );
  }

  @override
  void dispose() {
    _previewPlayingSub?.cancel();
    _previewProgressSub?.cancel();
    _sessionSub?.cancel();
    _libraryService.dispose();
    _playbackService.dispose();
    super.dispose();
  }
}
