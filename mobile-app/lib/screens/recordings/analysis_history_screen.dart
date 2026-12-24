import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/demo_audio_analysis_reports.dart';
import '../../models/audio_analysis_report.dart';
import 'audio_analysis_screen.dart';

class AnalysisHistoryScreen extends StatefulWidget {
  const AnalysisHistoryScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<AnalysisHistoryScreen> createState() => _AnalysisHistoryScreenState();
}

class _AnalysisHistoryScreenState extends State<AnalysisHistoryScreen> {
  late final List<AudioAnalysisReport> _reports =
      DemoAudioAnalysisReports.samples();
  final Set<String> _selectedIds = {};
  bool _isSelecting = false;

  void _toggleSelection(AudioAnalysisReport report) {
    setState(() {
      _isSelecting = true;
      if (!_selectedIds.add(report.id)) _selectedIds.remove(report.id);
    });
  }

  Future<void> _openReport(AudioAnalysisReport report) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AnalysisReportScreen(report: report),
      ),
    );
  }

  void _compareSelected() {
    if (_selectedIds.length != 2) return;
    final selected = _reports
        .where((report) => _selectedIds.contains(report.id))
        .toList();
    if (selected.length != 2) return;

    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Compare analysis previews'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final report in selected) ...[
              Text(
                report.fileName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                '${report.candidateCount} candidate windows · '
                '${report.dominantFrequencyHz} Hz dominant frequency · '
                '${Formatters.clock(report.durationSeconds)}',
              ),
              const SizedBox(height: 12),
            ],
            const Text(
              'Preview metrics only. These are DSP candidates, not AI species identifications.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        _previewNotice(),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Analysis history',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            if (_isSelecting)
              TextButton(
                onPressed: _selectedIds.length == 2 ? _compareSelected : null,
                child: Text('Compare (${_selectedIds.length}/2)'),
              )
            else ...[
              Text(
                '${_reports.length} reports',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
              IconButton(
                tooltip: 'Compare reports',
                onPressed: () => setState(() => _isSelecting = true),
                icon: const Icon(Icons.compare_arrows),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        for (final report in _reports) ...[
          _reportCard(report),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (_isSelecting)
          TextButton(
            onPressed: () => setState(() {
              _isSelecting = false;
              _selectedIds.clear();
            }),
            child: const Text('Cancel comparison'),
          ),
      ],
    );
    if (widget.embedded) return content;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Audio Analysis'),
        actions: [
          IconButton(
            tooltip: 'Analyze audio file',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AudioAnalysisScreen(),
              ),
            ),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: content,
    );
  }

  Widget _previewNotice() => Container(
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: AppColors.warningSoft,
      borderRadius: BorderRadius.circular(AppRadius.md),
      border: Border.all(color: AppColors.warning.withValues(alpha: 0.25)),
    ),
    child: const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, color: AppColors.warning, size: 20),
        SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            'Preview data only. History is not connected to Firebase or an AI service; candidate windows are not species identifications.',
            style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
          ),
        ),
      ],
    ),
  );

  Widget _reportCard(AudioAnalysisReport report) {
    final isSelected = _selectedIds.contains(report.id);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _isSelecting
            ? () => _toggleSelection(report)
            : () => _openReport(report),
        onLongPress: () => _toggleSelection(report),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isSelecting)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: Checkbox(
                    value: isSelected,
                    onChanged: (_) => _toggleSelection(report),
                  ),
                )
              else
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: const Icon(Icons.graphic_eq, color: AppColors.primary),
                ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            report.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        _StatusPill(status: report.status),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${Formatters.dateTime(report.analyzedAt)} · ${report.source.label}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (report.aruName != null)
                      Text(
                        report.aruName!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    const SizedBox(height: 8),
                    Text(
                      report.status == AudioAnalysisReportStatus.completed
                          ? '${Formatters.clock(report.durationSeconds)} · '
                                '${report.candidateCount} candidate '
                                'window${report.candidateCount == 1 ? '' : 's'}'
                          : report.statusMessage ?? 'Analysis is in progress',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              if (!_isSelecting)
                const Padding(
                  padding: EdgeInsets.only(left: AppSpacing.xs, top: 10),
                  child: Icon(Icons.chevron_right, color: AppColors.textMuted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class AnalysisReportScreen extends StatelessWidget {
  const AnalysisReportScreen({super.key, required this.report});

  final AudioAnalysisReport report;

  @override
  Widget build(BuildContext context) {
    final completed = report.status == AudioAnalysisReportStatus.completed;
    final candidateSeconds = report.candidateWindows.fold<int>(
      0,
      (total, event) => total + event.durationSeconds,
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Analysis report'),
        actions: [
          IconButton(
            tooltip: 'Export PDF unavailable in preview',
            onPressed: null,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          _previewNotice(),
          const SizedBox(height: AppSpacing.md),
          _sectionCard(
            title: 'Recording information',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  report.fileName,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                _detailRow('Source', report.source.label),
                if (report.aruName != null) _detailRow('ARU', report.aruName!),
                _detailRow('Analyzed', Formatters.dateTime(report.analyzedAt)),
                _detailRow(
                  'Duration',
                  Formatters.clock(report.durationSeconds),
                ),
                _detailRow('Status', _statusLabel(report.status)),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (completed) ...[
            _sectionCard(
              title: 'Audio visualization',
              subtitle:
                  'Illustrative preview, not rendered from this recording',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Waveform',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 68,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: const _WaveformPainter(),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Spectrogram · 400–4000 Hz',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 150,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _SpectrogramPreviewPainter(report),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('0:00', style: TextStyle(fontSize: 11)),
                      Text(
                        'Relative signal strength',
                        style: TextStyle(fontSize: 11),
                      ),
                      Text('End', style: TextStyle(fontSize: 11)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            _sectionCard(
              title: 'Frequency analysis',
              subtitle: 'Illustrative signal metrics',
              child: Column(
                children: [
                  _detailRow(
                    'Dominant frequency',
                    '${report.dominantFrequencyHz} Hz',
                  ),
                  _detailRow('RMS amplitude', report.rms.toStringAsFixed(3)),
                  _detailRow(
                    'Peak amplitude',
                    report.peakAmplitude.toStringAsFixed(2),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 72,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: const _FrequencyBarsPainter(),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ] else
            _sectionCard(
              title: 'Analysis in progress',
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LinearProgressIndicator(),
                  SizedBox(height: 10),
                  Text('The preview report has not completed processing.'),
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          _sectionCard(
            title: 'AI identification',
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.smart_toy_outlined, color: AppColors.textMuted),
                SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'AI identification is not connected in this preview. No species are being reported. DSP candidate windows below are not confirmed bird detections.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          _sectionCard(
            title: 'Acoustic metrics',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _detailRow('Candidate windows', '${report.candidateCount}'),
                _detailRow(
                  'Candidate duration',
                  Formatters.clock(candidateSeconds),
                ),
                _detailRow(
                  'Recording with candidates',
                  report.durationSeconds == 0
                      ? '—'
                      : '${(candidateSeconds * 100 / report.durationSeconds).toStringAsFixed(1)}%',
                ),
                const Divider(height: 22),
                if (report.candidateWindows.isEmpty)
                  const Text('No candidate windows available in this preview.')
                else
                  for (
                    var index = 0;
                    index < report.candidateWindows.length;
                    index++
                  )
                    _detailRow(
                      'Candidate ${index + 1} · ${Formatters.clock(report.candidateWindows[index].startSeconds)}',
                      '${report.candidateWindows[index].dominantFrequencyHz} Hz · '
                          '${report.candidateWindows[index].durationSeconds}s',
                    ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton.icon(
            onPressed: null,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Export PDF'),
          ),
          const SizedBox(height: 6),
          const Text(
            'PDF export becomes available when report storage is integrated.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _previewNotice() => Container(
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: AppColors.warningSoft,
      borderRadius: BorderRadius.circular(AppRadius.md),
      border: Border.all(color: AppColors.warning.withValues(alpha: 0.25)),
    ),
    child: const Text(
      'Illustrative preview report. Metrics and visualizations are sample data.',
      style: TextStyle(fontSize: 12, color: AppColors.textPrimary),
    ),
  );

  Widget _sectionCard({
    required String title,
    String? subtitle,
    required Widget child,
  }) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          child,
        ],
      ),
    ),
  );

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status});

  final AudioAnalysisReportStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, color, background) = switch (status) {
      AudioAnalysisReportStatus.completed => (
        'Completed',
        AppColors.success,
        AppColors.successSoft,
      ),
      AudioAnalysisReportStatus.processing => (
        'Processing',
        AppColors.info,
        AppColors.infoSoft,
      ),
      AudioAnalysisReportStatus.failed => (
        'Failed',
        AppColors.danger,
        AppColors.dangerSoft,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

String _statusLabel(AudioAnalysisReportStatus status) => switch (status) {
  AudioAnalysisReportStatus.completed => 'Completed',
  AudioAnalysisReportStatus.processing => 'Processing',
  AudioAnalysisReportStatus.failed => 'Failed',
};

class _WaveformPainter extends CustomPainter {
  const _WaveformPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.height / 2;
    final path = Path();
    for (var index = 0; index <= 120; index++) {
      final x = size.width * index / 120;
      final envelope = 0.18 + 0.62 * math.sin(index * 0.047).abs();
      final oscillation =
          math.sin(index * 0.39) * math.sin(index * 0.13) * envelope;
      final y = center + oscillation * center * 0.9;
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    canvas.drawLine(
      Offset(0, center),
      Offset(size.width, center),
      Paint()
        ..color = AppColors.border
        ..strokeWidth = 1,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.primary
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) => false;
}

class _SpectrogramPreviewPainter extends CustomPainter {
  const _SpectrogramPreviewPainter(this.report);

  final AudioAnalysisReport report;

  @override
  void paint(Canvas canvas, Size size) {
    const columns = 64;
    const rows = 22;
    final cellWidth = size.width / columns;
    final cellHeight = size.height / rows;
    final paint = Paint();

    for (var column = 0; column < columns; column++) {
      final time = column / columns * report.durationSeconds;
      for (var row = 0; row < rows; row++) {
        final frequency = 400 + row / (rows - 1) * 3600;
        var energy = 0.05;
        for (final window in report.candidateWindows) {
          final timeDistance = (time - window.startSeconds).abs();
          final frequencyDistance = (frequency - window.dominantFrequencyHz)
              .abs();
          final timeBand = math.max(0.0, 1 - timeDistance / 14);
          final frequencyBand = math.max(0.0, 1 - frequencyDistance / 500);
          energy = math.max(energy, timeBand * frequencyBand);
        }
        energy = energy.clamp(0.0, 1.0);
        paint.color = Color.lerp(
          AppColors.surfaceAlt,
          AppColors.primary,
          energy,
        )!;
        canvas.drawRect(
          Rect.fromLTWH(
            column * cellWidth,
            size.height - (row + 1) * cellHeight,
            cellWidth + 0.5,
            cellHeight + 0.5,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SpectrogramPreviewPainter oldDelegate) =>
      oldDelegate.report.id != report.id;
}

class _FrequencyBarsPainter extends CustomPainter {
  const _FrequencyBarsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const values = [0.18, 0.28, 0.22, 0.52, 0.8, 0.46, 0.31, 0.2, 0.13, 0.08];
    final barWidth = size.width / (values.length * 1.7);
    for (var index = 0; index < values.length; index++) {
      final barHeight = size.height * values[index];
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          index * size.width / values.length + barWidth * 0.35,
          size.height - barHeight,
          barWidth,
          barHeight,
        ),
        const Radius.circular(3),
      );
      canvas.drawRRect(
        rect,
        Paint()..color = index == 4 ? AppColors.accent : AppColors.primarySoft,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FrequencyBarsPainter oldDelegate) => false;
}
