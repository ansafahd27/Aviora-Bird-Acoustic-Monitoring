import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_theme.dart';
import '../../models/recording_config.dart';

class RecordingConfigScreen extends StatefulWidget {
  const RecordingConfigScreen({super.key, required this.aruId});

  final String aruId;

  @override
  State<RecordingConfigScreen> createState() => _RecordingConfigScreenState();
}

class _RecordingConfigScreenState extends State<RecordingConfigScreen> {
  late RecordingConfig _config;
  bool _hasPendingChanges = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _config = const RecordingConfig(
      enabled: true,
      durationSeconds: 10,
      intervalSeconds: 60,
      sampleRateHz: 48000,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Recording Configuration & Status')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          children: [
            _buildStatusSection(),
            const SizedBox(height: AppSpacing.md),
            _buildControlsSection(),
            const SizedBox(height: AppSpacing.lg),
            if (_hasPendingChanges)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isSaving ? null : _saveConfiguration,
                  icon: const Icon(
                    Icons.cloud_upload_outlined,
                    color: Colors.white,
                  ),
                  label: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Save & Apply to ARU',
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
    );
  }

  Widget _buildStatusSection() {
    return Container(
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
                'Live Recording Telemetry',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: const Text(
                  'NOT REPORTED',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Telemetry reported via gateway / BLE uplink',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const Divider(height: 24),
          Row(
            children: [
              Expanded(
                child: _buildTelemetryStat(
                  label: 'SD Card',
                  value: 'No data available',
                  icon: Icons.sd_card,
                  color: AppColors.textMuted,
                ),
              ),
              Expanded(
                child: _buildTelemetryStat(
                  label: 'Remaining Space',
                  value: 'No data available',
                  icon: Icons.pie_chart_outline,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _buildTelemetryStat(
                  label: 'Total Takes',
                  value: 'No recordings yet',
                  icon: Icons.library_music_outlined,
                  color: AppColors.textMuted,
                ),
              ),
              Expanded(
                child: _buildTelemetryStat(
                  label: 'Last Clip Length',
                  value: 'Never recorded',
                  icon: Icons.timer_outlined,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryStat({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Row(
      children: [
        CircleAvatar(
          radius: 16,
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: AppSpacing.sm),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
            Text(
              value,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildControlsSection() {
    return Container(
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
                'Acoustic Capture Parameters',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              Switch(
                value: _config.enabled,
                activeThumbColor: AppColors.primary,
                onChanged: (val) {
                  setState(() {
                    _config = _config.copyWith(enabled: val);
                    _hasPendingChanges = true;
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          _buildDurationSelector(),
          const Divider(height: 24),
          _buildIntervalSelector(),
          const Divider(height: 24),
          const Text(
            'Firmware Sample Rate:',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: 8,
            children: RecordingConfig.supportedSampleRates.map((rate) {
              final isSelected = _config.sampleRateHz == rate;
              return ChoiceChip(
                label: Text(_sampleRateLabel(rate)),
                selected: isSelected,
                onSelected: (selected) {
                  if (selected) {
                    setState(() {
                      _config = _config.copyWith(sampleRateHz: rate);
                      _hasPendingChanges = true;
                    });
                  }
                },
              );
            }).toList(),
          ),
          const Divider(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Audio Format',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Text(
                  'WAV (PCM 16-bit)',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _sampleRateLabel(int rate) => switch (rate) {
    16000 => '16 kHz',
    32000 => '32 kHz',
    44100 => '44.1 kHz',
    48000 => '48 kHz',
    _ => '$rate Hz',
  };

  Widget _buildDurationSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Recording Duration',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            Text(
              '${_config.durationSeconds} s',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: 8,
          children: RecordingConfig.supportedDurations.map((d) {
            final isSelected = _config.durationSeconds == d;
            return ChoiceChip(
              label: Text('$d s'),
              selected: isSelected,
              onSelected: (selected) {
                if (selected) {
                  setState(() {
                    _config = _config.copyWith(durationSeconds: d);
                    _hasPendingChanges = true;
                  });
                }
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildIntervalSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Interval Between Takes',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            Text(
              '${_config.intervalSeconds} s',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: 8,
          children: RecordingConfig.supportedIntervals.map((i) {
            final isSelected = _config.intervalSeconds == i;
            return ChoiceChip(
              label: Text(i == 0 ? 'Continuous' : '$i s'),
              selected: isSelected,
              onSelected: (selected) {
                if (selected) {
                  setState(() {
                    _config = _config.copyWith(intervalSeconds: i);
                    _hasPendingChanges = true;
                  });
                }
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  Future<void> _saveConfiguration() async {
    setState(() => _isSaving = true);
    try {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Remote duty-cycle & recording configuration unavailable – awaiting ARU firmware protocol integration.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }
}
