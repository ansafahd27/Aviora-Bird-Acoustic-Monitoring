import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/playback_session.dart';
import '../../models/aru_device.dart';
import '../../providers/device_provider.dart';
import '../../providers/audio_playback_provider.dart';

class AudioPlaybackControlScreen extends StatefulWidget {
  const AudioPlaybackControlScreen({
    super.key,
    required this.aruId,
    this.embedded = false,
  });

  final String aruId;
  final bool embedded;

  @override
  State<AudioPlaybackControlScreen> createState() =>
      _AudioPlaybackControlScreenState();
}

class _AudioPlaybackControlScreenState extends State<AudioPlaybackControlScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // Speaker Tone State
  int _selectedToneHz = 1000;
  int _toneDurationSeconds = 5;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<AudioPlaybackProvider>().loadLibrary();
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AudioPlaybackProvider>();
    final deviceProvider = context.watch<DeviceProvider>();
    final isBleConnected =
        deviceProvider.isBleConnected &&
        deviceProvider.bleConnectedDevice?.id == widget.aruId;

    if (!isBleConnected) {
      final bleRequiredView = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.bluetooth_disabled,
                    size: 48,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'BLE Connection Required',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Audio playback and SD card bird-call playback are only available when connected to this ARU via Bluetooth (BLE).',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      if (widget.embedded) {
        return ColoredBox(color: AppColors.background, child: bleRequiredView);
      }
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: const Text('Audio Control & Speaker Testing')),
        body: bleRequiredView,
      );
    }

    final tabBar = TabBar(
      controller: _tabController,
      labelColor: AppColors.primary,
      unselectedLabelColor: AppColors.textSecondary,
      indicatorColor: AppColors.primary,
      tabs: const [
        Tab(text: 'Bird Call Playback', icon: Icon(Icons.music_note)),
        Tab(text: 'Speaker Diagnostics', icon: Icon(Icons.volume_up)),
      ],
    );
    final content = Column(
      children: [
        if (!widget.embedded) tabBar,
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildBirdCallPlaybackTab(provider),
              _buildSpeakerTestTab(provider),
            ],
          ),
        ),
      ],
    );
    if (widget.embedded) {
      return ColoredBox(color: AppColors.background, child: content);
    }
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Audio Control & Speaker Testing')),
      body: content,
    );
  }

  // --- TAB 1: BIRD CALL PLAYBACK ---
  Widget _buildBirdCallPlaybackTab(AudioPlaybackProvider provider) {
    if (provider.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    Widget buildConfigurationSummary(BuildContext context) {
      final device = context
          .watch<DeviceProvider>()
          .devices
          .cast<AruDevice?>()
          .firstWhere((item) => item?.id == widget.aruId, orElse: () => null);
      final ble =
          context.watch<DeviceProvider>().latestBleStatus ??
          device?.localBleStatus;
      final firebase = device?.status.currentConfiguration;
      final appliedValue = device?.lastConfiguration;
      final applied = appliedValue?['playback'] as Map<String, dynamic>?;
      final playback = firebase?['playback'] as Map<String, dynamic>?;

      String value(Object? current, Object? fallback) =>
          (current ?? fallback ?? '—').toString();

      return Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Current / applied ARU audio configuration',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 4),
              Text(
                ble != null
                    ? 'Live values from BLE'
                    : 'Values from Firebase or last applied configuration',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
              const Divider(height: 20),
              Text(
                'Playback: ${(ble?.playEnabled ?? playback?['enabled'] ?? applied?['enabled']) == true ? 'Enabled' : 'Disabled'}',
              ),
              Text(
                'Duration: ${value(ble?.playSec, playback?['durationSeconds'] ?? applied?['durationSeconds'])} seconds',
              ),
              Text(
                'Repetitions: ${value(ble?.playRep, playback?['repetitions'] ?? applied?['repetitions'])}',
              ),
              Text(
                'Volume: ${value(ble?.playVol, playback?['volume'] ?? applied?['volume'])}%',
              ),
            ],
          ),
        ),
      );
    }

    final selected = provider.selectedAudio;
    final session = provider.currentSession;
    final isAruPlaying = session?.state == PlaybackCommandState.playing;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          buildConfigurationSummary(context),
          const SizedBox(height: AppSpacing.md),
          // Hardware Protocol Notice Banner
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            margin: const EdgeInsets.only(bottom: AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.warningSoft,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: AppColors.warning.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Icon(Icons.info_outline, color: AppColors.warning, size: 20),
                SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Hardware Notice: Remote audio playback and streaming are pending firmware speaker protocol integration. Phone preview is available.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.warning,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Connected ARU Target Banner
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.primarySoft,
                  child: Icon(
                    Icons.speaker,
                    color: AppColors.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Target Unit: ${widget.aruId}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Audio plays through physical external speaker',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Selected File Display Card & Hardware Actions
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
                const Text(
                  'Selected Call for ARU Playback:',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  selected?.fileName ?? 'No audio selected',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                if (selected?.speciesName != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Species: ${selected!.speciesName}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),

                // Volume Slider
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Speaker Playback Volume',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${provider.volume}%',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: provider.volume.toDouble(),
                  min: 0,
                  max: 100,
                  activeColor: AppColors.primary,
                  onChanged: (v) => provider.volume = v.round(),
                ),
                const Divider(height: 20),

                // Status indicator
                if (session != null) ...[
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    margin: const EdgeInsets.only(bottom: AppSpacing.md),
                    decoration: BoxDecoration(
                      color: isAruPlaying
                          ? AppColors.successSoft
                          : AppColors.surfaceAlt,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isAruPlaying ? Icons.volume_up : Icons.hourglass_top,
                          size: 18,
                          color: isAruPlaying
                              ? AppColors.success
                              : AppColors.primary,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          'Status: ${session.state.label}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isAruPlaying
                                ? AppColors.success
                                : AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Play / Stop Buttons for ARU
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Remote audio playback unavailable – awaiting ARU speaker firmware protocol integration.',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.play_arrow, color: Colors.white),
                        label: const Text(
                          'Play on ARU',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: isAruPlaying
                            ? () => provider.stopAruPlayback(widget.aruId)
                            : null,
                        icon: const Icon(Icons.stop, color: AppColors.danger),
                        label: const Text(
                          'Stop ARU',
                          style: TextStyle(color: AppColors.danger),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.danger),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          // Available Audio Files Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Bird Call Audio Library',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              Text(
                '${provider.library.length} available',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),

          // Audio Library List with Phone Preview
          ...provider.library.map((audio) {
            final isSelected = provider.selectedAudio?.id == audio.id;
            final isPreviewing =
                provider.playingAudioId == audio.id &&
                provider.isPreviewPlaying;

            return Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.xs),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: isSelected ? AppColors.primary : AppColors.border,
                  width: isSelected ? 1.5 : 1.0,
                ),
              ),
              child: ListTile(
                onTap: () => provider.selectAudio(audio),
                leading: IconButton(
                  icon: Icon(
                    isPreviewing
                        ? Icons.pause_circle_filled
                        : Icons.play_circle_outline,
                    color: AppColors.accent,
                    size: 32,
                  ),
                  tooltip: 'Preview on phone speaker',
                  onPressed: () => provider.togglePhonePreview(audio),
                ),
                title: Text(
                  audio.fileName,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  '${audio.speciesName ?? "Synthetic"} · ${Formatters.clock(audio.durationSeconds)} · ${Formatters.bytes(audio.sizeBytes)}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
                trailing: isSelected
                    ? const Icon(Icons.check_circle, color: AppColors.primary)
                    : const Icon(
                        Icons.radio_button_unchecked,
                        color: AppColors.textMuted,
                      ),
              ),
            );
          }),
        ],
      ),
    );
  }

  // --- TAB 2: SPEAKER TEST ---
  Widget _buildSpeakerTestTab(AudioPlaybackProvider provider) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Safety Warning Box
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.warningSoft,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(
                color: AppColors.warning.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.warning,
                  size: 24,
                ),
                SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Caution: Ensure the speaker horn is installed correctly and the surrounding environment is suitable before running the acoustic test tone.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.warning,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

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
                const Text(
                  'Speaker Diagnostic Calibration',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Emits a pure sine wave to verify driver coil and diaphragm integrity.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const Divider(height: 24),

                const Text(
                  'Select Test Frequency:',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 8,
                  children: [500, 700, 1000].map((freq) {
                    final isSelected = _selectedToneHz == freq;
                    return ChoiceChip(
                      label: Text('$freq Hz'),
                      selected: isSelected,
                      onSelected: (selected) {
                        if (selected) setState(() => _selectedToneHz = freq);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppSpacing.md),

                const Text(
                  'Duration:',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: 8,
                  children: [3, 5, 10].map((dur) {
                    final isSelected = _toneDurationSeconds == dur;
                    return ChoiceChip(
                      label: Text('$dur seconds'),
                      selected: isSelected,
                      onSelected: (selected) {
                        if (selected) {
                          setState(() => _toneDurationSeconds = dur);
                        }
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppSpacing.md),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Test Tone Volume',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${provider.volume}%',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: provider.volume.toDouble(),
                  min: 0,
                  max: 100,
                  activeColor: AppColors.primary,
                  onChanged: (v) => provider.volume = v.round(),
                ),
                const SizedBox(height: AppSpacing.md),

                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Speaker test tone unavailable – awaiting ARU speaker firmware protocol integration.',
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.play_arrow, color: Colors.white),
                    label: const Text(
                      'Start Speaker Test Tone',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
