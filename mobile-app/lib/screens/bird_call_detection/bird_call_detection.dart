
import 'package:flutter/material.dart';

class BirdCallDetectionScreen extends StatefulWidget {
  const BirdCallDetectionScreen({super.key});

  @override
  State<BirdCallDetectionScreen> createState() =>
      _BirdCallDetectionScreenState();
}

class _BirdCallDetectionScreenState
    extends State<BirdCallDetectionScreen> {
  static const int _recordingDurationSeconds = 180;

  static const List<_DetectionSegment> _demoSegments = [
    _DetectionSegment(start: 35, end: 42),
    _DetectionSegment(start: 80, end: 88),
    _DetectionSegment(start: 130, end: 137),
  ];

  bool _demoLoaded = false;
  int? _selectedSegmentIndex;

  String _formatTime(int seconds) {
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final remainder = (seconds % 60).toString().padLeft(2, '0');

    return '$minutes:$remainder';
  }

  void _loadDemo() {
    setState(() {
      _demoLoaded = true;
      _selectedSegmentIndex = null;
    });
  }

  void _selectSegment(int index) {
    setState(() {
      _selectedSegmentIndex = index;
    });

    final segment = _demoSegments[index];

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Selected simulated segment: '
                '${_formatTime(segment.start)}–'
                '${_formatTime(segment.end)}',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bird-Call Review'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // -------------------------------------------------
          // Prototype notice
          // -------------------------------------------------
          Card(
            color: Colors.orange.shade50,
            child: const Padding(
              padding: EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.science_outlined,
                    color: Colors.deepOrange,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'PROTOTYPE / SIMULATED RESULTS\n'
                          'This screen demonstrates the review workflow. '
                          'No audio has been analyzed and these timestamps '
                          'are examples, not real bird-call detections.',
                      style: TextStyle(
                        color: Colors.black87,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          Text(
            'Recording review',
            style: theme.textTheme.titleLarge,
          ),

          const SizedBox(height: 8),

          const Text(
            'Instead of listening to an entire recording, '
                'researchers could review the sections flagged '
                'as possible bird calls.',
          ),

          const SizedBox(height: 18),

          // -------------------------------------------------
          // Example recording
          // -------------------------------------------------
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.audio_file_outlined),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'REC00184.WAV',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 8),

                  const Text(
                    'Example recording • 03:00 duration',
                  ),

                  const SizedBox(height: 16),

                  FilledButton.icon(
                    onPressed: _demoLoaded ? null : _loadDemo,
                    icon: const Icon(
                      Icons.playlist_add_check,
                    ),
                    label: Text(
                      _demoLoaded
                          ? 'Demo results loaded'
                          : 'Load demo review results',
                    ),
                  ),
                ],
              ),
            ),
          ),

          // -------------------------------------------------
          // Results appear after loading the demo
          // -------------------------------------------------
          if (_demoLoaded) ...[
            const SizedBox(height: 20),

            Row(
              children: [
                Expanded(
                  child: Text(
                    'Recording timeline',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const Text(
                  '03:00',
                  style: TextStyle(
                    color: Colors.grey,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 8),

            _DetectionTimeline(
              recordingDuration: _recordingDurationSeconds,
              segments: _demoSegments,
              selectedSegmentIndex: _selectedSegmentIndex,
            ),

            const SizedBox(height: 8),

            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('00:00'),
                Text('01:00'),
                Text('02:00'),
                Text('03:00'),
              ],
            ),

            const SizedBox(height: 20),

            Text(
              'Possible bird-call segments',
              style: theme.textTheme.titleMedium,
            ),

            const SizedBox(height: 4),

            const Text(
              '3 simulated segments • '
                  'Tap to select a review window',
            ),

            const SizedBox(height: 12),

            ...List.generate(
              _demoSegments.length,
                  (index) {
                final segment = _demoSegments[index];

                final selected =
                    _selectedSegmentIndex == index;

                return Card(
                  color: selected
                      ? theme.colorScheme.primaryContainer
                      : null,
                  child: ListTile(
                    leading: CircleAvatar(
                      child: Text('${index + 1}'),
                    ),
                    title: Text(
                      '${_formatTime(segment.start)} – '
                          '${_formatTime(segment.end)}',
                    ),
                    subtitle: const Text(
                      'Possible call • Demo timestamp',
                    ),
                    trailing: Icon(
                      selected
                          ? Icons.check_circle
                          : Icons.chevron_right,
                    ),
                    onTap: () => _selectSegment(index),
                  ),
                );
              },
            ),

            // -------------------------------------------------
            // Selected review window
            // -------------------------------------------------
            if (_selectedSegmentIndex != null) ...[
              const SizedBox(height: 16),

              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment:
                    CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Selected review window',
                        style: theme.textTheme.titleMedium,
                      ),

                      const SizedBox(height: 8),

                      Text(
                        '${_formatTime(
                          _demoSegments[
                          _selectedSegmentIndex!]
                              .start,
                        )} – '
                            '${_formatTime(
                          _demoSegments[
                          _selectedSegmentIndex!]
                              .end,
                        )}',
                        style: theme.textTheme.headlineSmall,
                      ),

                      const SizedBox(height: 8),

                      const Text(
                        'A future audio player will jump to '
                            'this section of an imported WAV file.',
                      ),

                      const SizedBox(height: 12),

                      // FIX: Do not use const before
                      // OutlinedButton.icon.
                      OutlinedButton.icon(
                        onPressed: null,
                        icon: const Icon(
                          Icons.play_arrow,
                        ),
                        label: const Text(
                          'Audio playback (not connected yet)',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 16),

            const Text(
              'Note: A flagged segment is not proof '
                  'of a bird call. Real detection will '
                  'require audio input, signal analysis '
                  'and validation.',
              style: TextStyle(
                color: Colors.grey,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// -------------------------------------------------
// Data model for a highlighted timeline segment
// -------------------------------------------------
class _DetectionSegment {
  const _DetectionSegment({
    required this.start,
    required this.end,
  });

  final int start;
  final int end;
}

// -------------------------------------------------
// Visual timeline showing simulated call segments
// -------------------------------------------------
class _DetectionTimeline extends StatelessWidget {
  const _DetectionTimeline({
    required this.recordingDuration,
    required this.segments,
    required this.selectedSegmentIndex,
  });

  final int recordingDuration;
  final List<_DetectionSegment> segments;
  final int? selectedSegmentIndex;

  @override
  Widget build(BuildContext context) {
    final inactiveColor = Theme.of(context)
        .colorScheme
        .surfaceContainerHighest;

    return SizedBox(
      height: 44,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;

          return Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: inactiveColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),

              ...List.generate(
                segments.length,
                    (index) {
                  final segment = segments[index];

                  final left = width *
                      segment.start /
                      recordingDuration;

                  final segmentWidth = width *
                      (segment.end - segment.start) /
                      recordingDuration;

                  final selected =
                      selectedSegmentIndex == index;

                  return Positioned(
                    left: left,
                    width: segmentWidth,
                    top: selected ? 0 : 7,
                    bottom: selected ? 0 : 7,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: selected
                            ? Colors.deepOrange
                            : Colors.green,
                        borderRadius:
                        BorderRadius.circular(4),
                      ),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}