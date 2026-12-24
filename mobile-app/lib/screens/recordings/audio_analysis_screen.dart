import 'dart:io';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/theme/app_theme.dart';
import '../../services/audio/audio_analysis_service.dart';

class AudioAnalysisScreen extends StatefulWidget {
  const AudioAnalysisScreen({super.key, this.initialFile});

  final File? initialFile;

  @override
  State<AudioAnalysisScreen> createState() => _AudioAnalysisScreenState();
}

class _AudioAnalysisScreenState extends State<AudioAnalysisScreen> {
  final _service = const AudioAnalysisService();
  File? _file;
  AudioAnalysisResult? _result;
  String? _error;
  bool _isLoading = false;
  final _player = AudioPlayer();
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  Duration _playbackPosition = Duration.zero;
  bool _isPlaying = false;
  String? _loadedAudioPath;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _file = widget.initialFile;
      _analyze();
    }
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _playerStateSubscription?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _pickAudio() async {
    final picked = await FilePicker.pickFiles(type: FileType.audio);
    final path = picked.isEmpty ? null : picked.first.path;
    if (path == null) return;
    if (!mounted) return;
    setState(() {
      _file = File(path);
      _result = null;
      _error = null;
      _playbackPosition = Duration.zero;
      _isPlaying = false;
      _loadedAudioPath = null;
    });
    await _analyze();
  }

  Future<void> _togglePlayback() async {
    final file = _file;
    if (file == null) return;
    try {
      if (_loadedAudioPath != file.path) {
        await _player.stop();
        await _player.setFilePath(file.path);
        _loadedAudioPath = file.path;
        _positionSubscription ??= _player.positionStream.listen((position) {
          if (mounted) setState(() => _playbackPosition = position);
        });
        _playerStateSubscription ??= _player.playerStateStream.listen((state) {
          if (!mounted) return;
          setState(() {
            _isPlaying = state.playing;
            if (state.processingState == ProcessingState.completed) {
              _playbackPosition = Duration.zero;
            }
          });
        });
      }
      if (_player.playing) {
        await _player.pause();
      } else {
        await _player.play();
      }
      if (mounted) setState(() => _isPlaying = _player.playing);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Unable to play this audio: $error');
      }
    }
  }

  Future<void> _seekSpectrogram(double fraction) async {
    final duration = _player.duration ?? _result?.duration;
    if (duration == null) return;
    final position = duration * fraction.clamp(0.0, 1.0);
    await _player.seek(position);
    if (mounted) setState(() => _playbackPosition = position);
  }

  Future<void> _playDetectedCall(Duration start) async {
    final file = _file;
    if (file == null) return;
    try {
      if (_loadedAudioPath != file.path) {
        await _player.setFilePath(file.path);
        _loadedAudioPath = file.path;
      }
      _positionSubscription ??= _player.positionStream.listen((position) {
        if (mounted) setState(() => _playbackPosition = position);
      });
      _playerStateSubscription ??= _player.playerStateStream.listen((state) {
        if (!mounted) return;
        setState(() {
          _isPlaying = state.playing;
          if (state.processingState == ProcessingState.completed) {
            _playbackPosition = Duration.zero;
          }
        });
      });
      await _player.seek(start);
      await _player.play();
      if (mounted) setState(() => _isPlaying = true);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'Unable to play this call: $error');
      }
    }
  }

  Future<void> _analyze() async {
    final file = _file;
    if (file == null) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final result = await _service.analyze(file);
      if (mounted) setState(() => _result = result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Audio Analysis'),
        actions: [
          IconButton(
            onPressed: _pickAudio,
            icon: const Icon(Icons.folder_open),
            tooltip: 'Select audio file',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          FilledButton.icon(
            onPressed: _isLoading ? null : _pickAudio,
            icon: const Icon(Icons.audio_file),
            label: Text(
              _file == null ? 'Select WAV audio' : 'Select another audio',
            ),
          ),
          if (_file != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _file!.path,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (_isLoading) ...[
            const SizedBox(height: AppSpacing.lg),
            const Center(child: CircularProgressIndicator()),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(_error!, style: const TextStyle(color: AppColors.danger)),
          ],
          if (result != null) ...[
            const SizedBox(height: AppSpacing.md),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          result.hasPotentialBirdCalls
                              ? Icons.visibility
                              : Icons.visibility_off,
                          color: result.hasPotentialBirdCalls
                              ? AppColors.success
                              : AppColors.textMuted,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            result.hasPotentialBirdCalls
                                ? 'Potential calls detected'
                                : 'No clear calls detected',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: _togglePlayback,
                          tooltip: _isPlaying ? 'Pause audio' : 'Play audio',
                          icon: Icon(
                            _isPlaying
                                ? Icons.pause_circle_filled
                                : Icons.play_circle_filled,
                            color: AppColors.primary,
                            size: 34,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      '${result.minFrequencyHz}–${result.maxFrequencyHz} Hz view · ${result.detectedWindows.length} candidate window${result.detectedWindows.length == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (result.detectedWindows.isNotEmpty) ...[
                      const Divider(height: AppSpacing.lg),
                      const Text(
                        'Potential calls',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      ...result.detectedWindows.asMap().entries.map(
                        (entry) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          leading: IconButton(
                            onPressed: () => _playDetectedCall(entry.value),
                            icon: const Icon(
                              Icons.play_circle_outline,
                              color: AppColors.primary,
                            ),
                            tooltip: 'Play from ${_formatTime(entry.value)}',
                          ),
                          title: Text('Candidate ${entry.key + 1}'),
                          subtitle: Text(
                            'Starts at ${_formatTime(entry.value)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Duration: ${result.duration.inSeconds}s · Sample rate: ${result.sampleRate} Hz',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.sm,
                  AppSpacing.sm,
                  AppSpacing.sm,
                  AppSpacing.md,
                ),
                child: Column(
                  children: [
                    SizedBox(
                      height: 280,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final durationMs = result.duration.inMilliseconds;
                          final fraction = durationMs == 0
                              ? 0.0
                              : _playbackPosition.inMilliseconds / durationMs;
                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (details) => _seekSpectrogram(
                              details.localPosition.dx / constraints.maxWidth,
                            ),
                            onHorizontalDragUpdate: (details) =>
                                _seekSpectrogram(
                                  details.localPosition.dx /
                                      constraints.maxWidth,
                                ),
                            child: CustomPaint(
                              painter: _SpectrogramPainter(
                                result.spectrogram,
                                playheadFraction: fraction,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _formatTime(_playbackPosition),
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const Text(
                          'Tap or drag to seek',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                        Text(
                          _formatTime(result.duration),
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'Spectrogram shows relative activity between 400 and 4000 Hz. Brighter bands indicate stronger signal in that range.',
              style: TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
          ],
        ],
      ),
    );
  }

  String _formatTime(Duration value) =>
      '${value.inMinutes.toString().padLeft(2, '0')}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';
}

class _SpectrogramPainter extends CustomPainter {
  const _SpectrogramPainter(this.rows, {this.playheadFraction = 0});
  final List<List<double>> rows;
  final double playheadFraction;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    if (rows.isEmpty) return;
    final paint = Paint();
    final columnWidth = size.width / rows.length;
    for (var x = 0; x < rows.length; x++) {
      final row = rows[x];
      for (var y = 0; y < row.length; y++) {
        final intensity = row[y].clamp(0.0, 1.0);
        paint.color = HSVColor.fromAHSV(
          1,
          240 - intensity * 240,
          0.85,
          0.15 + intensity * 0.85,
        ).toColor();
        final top = size.height * (1 - (y + 1) / row.length);
        canvas.drawRect(
          Rect.fromLTWH(
            x * columnWidth,
            top,
            columnWidth + 1,
            size.height / row.length + 1,
          ),
          paint,
        );
      }
    }
    final playheadX = size.width * playheadFraction.clamp(0.0, 1.0);
    canvas.drawRect(
      Rect.fromLTWH(playheadX - 1, 0, 2, size.height),
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _SpectrogramPainter oldDelegate) =>
      oldDelegate.rows != rows ||
      oldDelegate.playheadFraction != playheadFraction;
}
