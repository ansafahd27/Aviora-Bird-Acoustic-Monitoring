import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/aru_recording.dart';
import '../../providers/recordings_provider.dart';
import 'analysis_history_screen.dart';
import 'audio_analysis_screen.dart';

class RecordingsScreen extends StatefulWidget {
  const RecordingsScreen({super.key, this.initialAruFilter});

  final String? initialAruFilter;

  @override
  State<RecordingsScreen> createState() => _RecordingsScreenState();
}

class _RecordingsScreenState extends State<RecordingsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _currentlyPlayingPath;
  int _activeTabIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(_handleTabChange);
    _audioPlayer.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        if (mounted) setState(() => _currentlyPlayingPath = null);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final p = context.read<RecordingsProvider>();
      if (widget.initialAruFilter != null) {
        p.setFilterAruId(widget.initialAruFilter);
      }
      p.loadRecordings();
      if (widget.initialAruFilter != null) {
        p.loadSdCardRecordings(widget.initialAruFilter!);
      }
    });
  }

  void _handleTabChange() {
    if (_activeTabIndex == _tabController.index) return;
    _activeTabIndex = _tabController.index;
    setState(() {});
  }

  @override
  void dispose() {
    _tabController.removeListener(_handleTabChange);
    _tabController.dispose();
    _searchController.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<void> _togglePlayback(String filePath) async {
    try {
      if (_currentlyPlayingPath == filePath && _audioPlayer.playing) {
        await _audioPlayer.pause();
        setState(() => _currentlyPlayingPath = null);
      } else {
        await _audioPlayer.setFilePath(filePath);
        await _audioPlayer.play();
        setState(() => _currentlyPlayingPath = filePath);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Playback error: $e')));
      }
    }
  }

  Future<void> _downloadRecording(AruRecording recording) async {
    try {
      await context.read<RecordingsProvider>().downloadRecording(recording);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${recording.fileName} saved to Library & Downloads'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Download failed: $error'),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<RecordingsProvider>();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Recordings'),
        actions: [
          IconButton(
            icon: const Icon(Icons.analytics_outlined),
            tooltip: 'Analyze audio / spectrogram',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AudioAnalysisScreen()),
              );
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          labelColor: AppColors.primary,
          unselectedLabelColor: AppColors.textSecondary,
          indicatorColor: AppColors.primary,
          tabs: const [
            Tab(text: 'Library & Downloads', icon: Icon(Icons.folder_special)),
            Tab(text: 'ARU SD Card', icon: Icon(Icons.sd_storage)),
            Tab(text: 'Analysis History', icon: Icon(Icons.analytics_outlined)),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_activeTabIndex != 2)
            Container(
              color: AppColors.surface,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: 'Search audio files',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            provider.setSearchQuery('');
                            setState(() {});
                          },
                        )
                      : null,
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
                onChanged: (value) {
                  provider.setSearchQuery(value);
                  setState(() {});
                },
              ),
            ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildLibraryTab(provider),
                _buildSdCardTab(provider),
                const AnalysisHistoryScreen(embedded: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- TAB 1: LIBRARY & DOWNLOADS ---
  Widget _buildLibraryTab(RecordingsProvider provider) {
    if (provider.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final recordings = provider.filteredRecordings;
    if (recordings.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.audio_file_outlined,
              size: 48,
              color: AppColors.textMuted,
            ),
            SizedBox(height: AppSpacing.sm),
            Text(
              'No recordings found',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(AppSpacing.md),
      itemCount: recordings.length,
      itemBuilder: (context, index) {
        final r = recordings[index];
        final isDownloaded = r.isDownloaded;

        final isPlaying = isDownloaded && _currentlyPlayingPath == r.localPath;

        return Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.xs),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(
              color: isPlaying ? AppColors.primary : AppColors.border,
              width: isPlaying ? 1.5 : 1.0,
            ),
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: isPlaying
                  ? AppColors.primary
                  : (isDownloaded
                        ? AppColors.successSoft
                        : AppColors.accentSoft),
              child: IconButton(
                icon: Icon(
                  isPlaying
                      ? Icons.pause
                      : (isDownloaded
                            ? Icons.play_arrow
                            : Icons.cloud_outlined),
                  color: isPlaying
                      ? Colors.white
                      : (isDownloaded ? AppColors.success : AppColors.accent),
                  size: 20,
                ),
                onPressed: isDownloaded && r.localPath != null
                    ? () => _togglePlayback(r.localPath!)
                    : null,
              ),
            ),
            title: Text(
              r.fileName,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: isPlaying ? AppColors.primary : AppColors.textPrimary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${r.aruId} · ${Formatters.clock(r.durationSeconds)} · ${Formatters.bytes(r.sizeBytes)} · ${Formatters.relative(r.recordedAt)}${isPlaying ? " · PLAYING" : ""}',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
            onTap: isDownloaded && r.localPath != null
                ? () => _togglePlayback(r.localPath!)
                : null,
            trailing: PopupMenuButton<String>(
              onSelected: (action) {
                if (action == 'share') {
                  provider.shareRecording(r);
                } else if (action == 'analyze' && r.localPath != null) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          AudioAnalysisScreen(initialFile: File(r.localPath!)),
                    ),
                  );
                } else if (action == 'delete') {
                  _confirmDelete(context, r, provider);
                }
              },
              itemBuilder: (context) => [
                if (isDownloaded)
                  const PopupMenuItem(
                    value: 'share',
                    child: Row(
                      children: [
                        Icon(Icons.share, size: 18),
                        SizedBox(width: 8),
                        Text('Share / Export WAV'),
                      ],
                    ),
                  ),
                if (isDownloaded)
                  const PopupMenuItem(
                    value: 'analyze',
                    child: Row(
                      children: [
                        Icon(Icons.analytics_outlined, size: 18),
                        SizedBox(width: 8),
                        Text('Analyze spectrogram'),
                      ],
                    ),
                  ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete, color: AppColors.danger, size: 18),
                      SizedBox(width: 8),
                      Text('Delete', style: TextStyle(color: AppColors.danger)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // --- TAB 2: ARU SD CARD BROWSER ---
  Widget _buildSdCardTab(RecordingsProvider provider) {
    final sdInfo = provider.sdCardInfo;
    final sdList = provider.sdRecordings;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // SD Storage Metric Card
          if (sdInfo != null) ...[
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'MicroSD Capacity & Health',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        '${Formatters.bytes(sdInfo.usedBytes)} / ${Formatters.bytes(sdInfo.totalBytes)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  LinearProgressIndicator(
                    value: sdInfo.usedFraction,
                    backgroundColor: AppColors.surfaceAlt,
                    color: sdInfo.usedFraction > 0.9
                        ? AppColors.danger
                        : AppColors.primary,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${sdInfo.recordingCount} takes on card',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                      Text(
                        '${Formatters.bytes(sdInfo.freeBytes)} remaining',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],

          // Recordings on Card Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Files on ARU MicroSD Card',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              Text(
                '${sdList.length} files',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),

          if (sdList.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(32.0),
                child: Text(
                  'No SD card recordings found or ARU not connected.',
                ),
              ),
            )
          else
            ...sdList.map((rec) {
              final progress = provider.downloadProgress[rec.id];
              final isDownloading = progress != null;

              return Container(
                margin: const EdgeInsets.only(bottom: AppSpacing.xs),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: AppColors.border),
                ),
                child: ListTile(
                  leading: const Icon(
                    Icons.audio_file,
                    color: AppColors.primary,
                  ),
                  title: Text(
                    rec.fileName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: isDownloading
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            LinearProgressIndicator(value: progress),
                            const SizedBox(height: 2),
                            Text(
                              'Downloading via BLE chunked transfer ${(progress * 100).toInt()}%...',
                              style: const TextStyle(
                                fontSize: 10,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          '${Formatters.clock(rec.durationSeconds)} · ${Formatters.bytes(rec.sizeBytes)} · ${Formatters.relative(rec.recordedAt)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                  trailing: isDownloading
                      ? null
                      : IconButton(
                          icon: const Icon(
                            Icons.download_rounded,
                            color: AppColors.primary,
                          ),
                          tooltip: 'Download to phone',
                          onPressed: () => _downloadRecording(rec),
                        ),
                ),
              );
            }),
        ],
      ),
    );
  }

  void _confirmDelete(
    BuildContext context,
    AruRecording r,
    RecordingsProvider p,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Recording?'),
        content: Text('Are you sure you want to delete ${r.fileName}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () {
              p.deleteRecording(r);
              Navigator.of(ctx).pop();
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
