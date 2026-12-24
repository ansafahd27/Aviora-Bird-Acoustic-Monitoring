import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';

class AruBlePlaybackTestCard extends StatefulWidget {
  const AruBlePlaybackTestCard({
    super.key,
    required this.isConnectedAndAuthenticated,
    required this.onRunTest,
  });

  final bool isConnectedAndAuthenticated;
  final Future<void> Function() onRunTest;

  @override
  State<AruBlePlaybackTestCard> createState() => _AruBlePlaybackTestCardState();
}

class _AruBlePlaybackTestCardState extends State<AruBlePlaybackTestCard> {
  String? _result;
  bool _isRunning = false;
  bool _isUnsupported = false;
  bool _isError = false;

  @override
  void didUpdateWidget(covariant AruBlePlaybackTestCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isConnectedAndAuthenticated !=
        widget.isConnectedAndAuthenticated) {
      _result = null;
      _isUnsupported = false;
      _isError = false;
      _isRunning = false;
    }
  }

  Future<void> _runTest() async {
    if (!widget.isConnectedAndAuthenticated || _isRunning) return;
    setState(() {
      _isRunning = true;
      _result = 'Checking BLE speaker-test support…';
      _isUnsupported = false;
      _isError = false;
    });

    try {
      await widget.onRunTest();
      if (!mounted) return;
      setState(() {
        _result = 'Test command completed.';
      });
    } on UnsupportedError catch (error) {
      if (!mounted) return;
      setState(() {
        _result = '${error.message} No command was sent to the ARU.';
        _isUnsupported = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _result = 'Playback test failed: $error';
        _isError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _isRunning = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final warning =
        _isUnsupported || _isError || !widget.isConnectedAndAuthenticated;
    final color = warning ? AppColors.warning : AppColors.textSecondary;
    final statusLabel = !widget.isConnectedAndAuthenticated
        ? 'BLE required'
        : _isUnsupported
        ? 'Unsupported'
        : _isError
        ? 'Error'
        : 'Firmware pending';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.volume_up_outlined, size: 20),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'BLE playback test',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  statusLabel,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              widget.isConnectedAndAuthenticated
                  ? (_result ??
                        'A BLE speaker-test command is not available in the current ARU firmware.')
                  : 'Connect and authenticate this ARU over BLE to check playback-test support.',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: widget.isConnectedAndAuthenticated && !_isRunning
                    ? _runTest
                    : null,
                icon: _isRunning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow, size: 18),
                label: Text(
                  _isRunning ? 'Checking support' : 'Run BLE playback test',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
