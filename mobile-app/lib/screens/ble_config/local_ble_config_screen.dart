import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/aru_ble_status.dart';
import '../../models/aru_device.dart';
import '../../providers/device_provider.dart';

class LocalBleConfigScreen extends StatefulWidget {
  const LocalBleConfigScreen({super.key, required this.device});

  final AruDevice device;

  @override
  State<LocalBleConfigScreen> createState() => _LocalBleConfigScreenState();
}

class _LocalBleConfigScreenState extends State<LocalBleConfigScreen> {
  // Editing state
  final _recordSecController = TextEditingController();
  final _playSecController = TextEditingController();
  final _playRepController = TextEditingController();
  final _playVolController = TextEditingController();
  bool _playEnabled = false;
  int _sampleRateHz = 32000;

  // Duty cycles
  bool _d1Enabled = false;
  int _d1StartH = 17, _d1StartM = 0, _d1EndH = 22, _d1EndM = 0;

  bool _d2Enabled = false;
  int _d2StartH = 3, _d2StartM = 0, _d2EndH = 5, _d2EndM = 0;

  bool _d3Enabled = false;
  int _d3StartH = 8, _d3StartM = 0, _d3EndH = 11, _d3EndM = 0;

  bool _isSyncingRtc = false;
  bool _isApplyingConfiguration = false;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _recordSecController.text = '10';
    _playSecController.text = '10';
    _playRepController.text = '2';
    _playVolController.text = '50';
    _populateFromBleStatus(widget.device.localBleStatus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadCurrentConfiguration();
    });
  }

  Future<void> _loadCurrentConfiguration() async {
    final provider = context.read<DeviceProvider>();
    if (!provider.isBleConnected ||
        provider.bleConnectedDevice?.id != widget.device.id) {
      return;
    }

    try {
      final status = await provider.requestBleStatus();
      if (mounted) {
        setState(() => _populateFromBleStatus(status, overwrite: true));
      }
    } catch (e) {
      debugPrint('BLE configuration refresh failed: $e');
    }
  }

  void _populateFromBleStatus(AruBleStatus? status, {bool overwrite = false}) {
    if (status == null) return;
    if ((overwrite || _recordSecController.text.isEmpty) &&
        status.recordSec != null) {
      _recordSecController.text = status.recordSec.toString();
    }
    if ((overwrite || _playSecController.text.isEmpty) &&
        status.playSec != null) {
      _playSecController.text = status.playSec.toString();
    }
    if ((overwrite || _playRepController.text.isEmpty) &&
        status.playRep != null) {
      _playRepController.text = status.playRep.toString();
    }
    if ((overwrite || _playVolController.text.isEmpty) &&
        status.playVol != null) {
      _playVolController.text = status.playVol.toString();
    }
    if (status.playEnabled != null) {
      _playEnabled = status.playEnabled!;
    }
    if (status.sampleRateHz != null) {
      _sampleRateHz = status.sampleRateHz!;
    }

    if (status.dutyWindows.containsKey('D1')) {
      final w = status.dutyWindows['D1']!;
      _d1Enabled = w.enabled;
      _d1StartH = w.startHour;
      _d1StartM = w.startMinute;
      _d1EndH = w.endHour;
      _d1EndM = w.endMinute;
    }
    if (status.dutyWindows.containsKey('D2')) {
      final w = status.dutyWindows['D2']!;
      _d2Enabled = w.enabled;
      _d2StartH = w.startHour;
      _d2StartM = w.startMinute;
      _d2EndH = w.endHour;
      _d2EndM = w.endMinute;
    }
    if (status.dutyWindows.containsKey('D3')) {
      final w = status.dutyWindows['D3']!;
      _d3Enabled = w.enabled;
      _d3StartH = w.startHour;
      _d3StartM = w.startMinute;
      _d3EndH = w.endHour;
      _d3EndM = w.endMinute;
    }
  }

  @override
  void dispose() {
    _recordSecController.dispose();
    _playSecController.dispose();
    _playRepController.dispose();
    _playVolController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DeviceProvider>();
    final isConnected =
        provider.isBleConnected &&
        provider.bleConnectedDevice?.id == widget.device.id;
    final bleStatus = provider.latestBleStatus ?? widget.device.localBleStatus;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Local ARU Configuration'),
        actions: [
          IconButton(
            icon: _isRefreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.refresh),
            tooltip: 'Request status (GET)',
            onPressed: isConnected && !_isRefreshing ? _handleRefresh : null,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          // Connection banner & LED indication
          _buildConnectionHeader(isConnected, provider.deviceInfoString),
          const SizedBox(height: AppSpacing.md),

          // Live Device Telemetry Card (Battery, SD, RTC, Voltage)
          _buildTelemetryCard(bleStatus),
          const SizedBox(height: AppSpacing.md),

          // RTC Clock Synchronization Card
          _buildRtcSyncCard(bleStatus, isConnected),
          const SizedBox(height: AppSpacing.md),

          // Recording Configuration
          _buildRecordingConfigCard(isConnected),
          const SizedBox(height: AppSpacing.md),

          // Playback Configuration
          _buildPlaybackConfigCard(isConnected),
          const SizedBox(height: AppSpacing.md),

          // Duty Windows Configuration (D1, D2, D3)
          _buildDutyCycleSection(isConnected),
          const SizedBox(height: AppSpacing.lg),

          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: isConnected && !_isApplyingConfiguration
                  ? _handleApplyConfiguration
                  : null,
              icon: _isApplyingConfiguration
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: Text(
                _isApplyingConfiguration
                    ? 'Applying to ARU…'
                    : 'Apply All Settings to ARU NVS',
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Disconnect Button
          if (isConnected)
            OutlinedButton.icon(
              onPressed: () async {
                await provider.disconnectBle();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Disconnected from local BLE service.'),
                    ),
                  );
                  Navigator.pop(context);
                }
              },
              icon: const Icon(
                Icons.bluetooth_disabled,
                color: AppColors.danger,
              ),
              label: const Text(
                'Disconnect Local BLE',
                style: TextStyle(color: AppColors.danger),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppColors.danger),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildConnectionHeader(bool isConnected, String? deviceInfo) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: isConnected ? AppColors.success : AppColors.border,
          width: isConnected ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: isConnected
                    ? AppColors.successSoft
                    : AppColors.surfaceAlt,
                child: Icon(
                  isConnected
                      ? Icons.bluetooth_connected
                      : Icons.bluetooth_disabled,
                  color: isConnected ? AppColors.success : AppColors.textMuted,
                  size: 20,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isConnected
                          ? 'Connected locally via BLE'
                          : 'Disconnected from ARU',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      deviceInfo != null && deviceInfo.isNotEmpty
                          ? deviceInfo
                          : 'AVIORA-ARU001 (Service Mode)',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isConnected
                      ? AppColors.successSoft
                      : AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Text(
                  isConnected ? 'GREEN LED ON' : 'RED BLINKING',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isConnected ? AppColors.success : AppColors.danger,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'LED Indication: Red LED blinks during advertising; Green LED remains ON after authentication. BLE is a local service channel and does not overwrite cloud Firebase state.',
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryCard(AruBleStatus? status) {
    final battVolts = status?.batteryVoltage != null
        ? '${status!.batteryVoltage!.toStringAsFixed(2)} V'
        : 'Not reported';
    final battPercent = status?.batteryPercent != null
        ? '${status!.batteryPercent}%'
        : 'Not reported';
    final sdFree = status?.sdFreePercent != null
        ? '${status!.sdFreePercent}% free'
        : 'No data available';
    final fw = status?.firmwareVersion ?? '1.0.0';
    final cfgVer = status?.configVersion != null
        ? 'v${status!.configVersion}'
        : '—';
    final deviceState = status?.deviceState ?? 'Unknown';
    final gps = status?.gpsActive == true
        ? 'Active'
        : status?.latitude != null && status?.longitude != null
        ? 'Fix available'
        : 'Inactive';
    final recording = status?.recordingState == true ? 'Recording' : 'Idle';
    final playback = status?.playbackState == true ? 'Playing' : 'Idle';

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
                'Local Device Telemetry',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              if (status?.lastSyncedAt != null)
                Text(
                  'Last synced locally: ${Formatters.relative(status!.lastSyncedAt)}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
          const Divider(height: 20),
          Row(
            children: [
              Expanded(
                child: _buildTelemetryBlock(
                  label: 'Battery ($battVolts)',
                  value: battPercent,
                  icon: Icons.battery_charging_full,
                  color: (status?.batteryPercent ?? 100) < 20
                      ? AppColors.danger
                      : AppColors.success,
                ),
              ),
              Expanded(
                child: _buildTelemetryBlock(
                  label: 'SD Card Space',
                  value: sdFree,
                  icon: Icons.sd_storage,
                  color: AppColors.accent,
                ),
              ),
              Expanded(
                child: _buildTelemetryBlock(
                  label: 'Firmware / Config',
                  value: '$fw ($cfgVer)',
                  icon: Icons.memory,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          const Divider(height: 1),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            children: [
              _buildStatusValue('Device state', deviceState),
              _buildStatusValue('GPS', gps),
              _buildStatusValue('Recording', recording),
              _buildStatusValue('Playback', playback),
              if (status?.playbackFile != null)
                _buildStatusValue('Playback file', status!.playbackFile!),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRtcSyncCard(AruBleStatus? status, bool isConnected) {
    final rtcTime = status?.rtcDateTime;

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
              Row(
                children: const [
                  Icon(Icons.access_time, color: AppColors.primary, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'RTC Time Synchronization',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ],
              ),
              ElevatedButton.icon(
                onPressed: isConnected && !_isSyncingRtc
                    ? _handleSyncRtc
                    : null,
                icon: _isSyncingRtc
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.sync, size: 16),
                label: const Text('Sync with Phone'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  textStyle: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            rtcTime != null
                ? 'ARU Internal Clock: ${rtcTime.toLocal()} (${status!.rtcSeconds} epoch s)'
                : 'ARU Internal Clock: Not synchronized / unavailable',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecordingConfigCard(bool isConnected) {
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
          const Text(
            'Recording Configuration (RECORD_SEC)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 4),
          const Text(
            'Configure continuous recording duration in seconds (1–3600 seconds).',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.sm),
          const Text(
            'Sample rate',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children:
                [
                  [
                    16000,
                    '16 kHz',
                    'Voice and low-frequency acoustic monitoring',
                  ],
                  [32000, '32 kHz', 'Wildlife acoustic monitoring'],
                  [44100, '44.1 kHz', 'High-quality audio'],
                  [48000, '48 kHz', 'High-quality acoustic recording'],
                ].map((option) {
                  final rate = option[0] as int;
                  return ChoiceChip(
                    label: Text(option[1] as String),
                    selected: _sampleRateHz == rate,
                    tooltip: option[2] as String,
                    onSelected: (selected) {
                      if (selected) setState(() => _sampleRateHz = rate);
                    },
                  );
                }).toList(),
          ),
          const SizedBox(height: AppSpacing.sm),
          _buildDurationSetting(
            label: 'Recording duration',
            controller: _recordSecController,
            minimumSeconds: 1,
          ),
        ],
      ),
    );
  }

  Widget _buildPlaybackConfigCard(bool isConnected) {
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
                'Playback Configuration (Lure / Speaker)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              Switch(
                value: _playEnabled,
                activeThumbColor: AppColors.primary,
                onChanged: (v) => setState(() => _playEnabled = v),
              ),
            ],
          ),
          const Text(
            'Configure lure playback duration, repetitions, and output volume.',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.sm),
          _buildDurationSetting(
            label: 'Playback duration',
            controller: _playSecController,
            minimumSeconds: 0,
          ),
          _buildSliderSetting(
            label: 'Repetitions',
            value: _sliderValue(_playRepController, 2, 0, 10),
            min: 0,
            max: 10,
            divisions: 10,
            suffix: 'times',
            onChanged: (value) => setState(
              () => _playRepController.text = value.round().toString(),
            ),
          ),
          _buildSliderSetting(
            label: 'Speaker volume',
            value: _sliderValue(_playVolController, 50, 0, 100),
            min: 0,
            max: 100,
            divisions: 100,
            suffix: '%',
            onChanged: (value) => setState(
              () => _playVolController.text = value.round().toString(),
            ),
          ),
          if (MediaQuery.of(context).accessibleNavigation)
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _playSecController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Duration (s)',
                      hintText: '10',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _playRepController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Repetitions (0–10)',
                      hintText: '2',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _playVolController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Volume (0–100%)',
                      hintText: '80',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildDutyCycleSection(bool isConnected) {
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
          const Text(
            'Duty Windows (D1, D2, D3)',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 4),
          const Text(
            'Configure 3 independent daily operating windows stored in ARU NVS.',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const Divider(height: 20),

          // Window D1
          _buildDutyWindowRow(
            'D1',
            _d1Enabled,
            _d1StartH,
            _d1StartM,
            _d1EndH,
            _d1EndM,
            (en) => setState(() => _d1Enabled = en),
            (sh, sm, eh, em) {
              setState(() {
                _d1StartH = sh;
                _d1StartM = sm;
                _d1EndH = eh;
                _d1EndM = em;
              });
            },
          ),
          const Divider(height: 16),

          // Window D2
          _buildDutyWindowRow(
            'D2',
            _d2Enabled,
            _d2StartH,
            _d2StartM,
            _d2EndH,
            _d2EndM,
            (en) => setState(() => _d2Enabled = en),
            (sh, sm, eh, em) {
              setState(() {
                _d2StartH = sh;
                _d2StartM = sm;
                _d2EndH = eh;
                _d2EndM = em;
              });
            },
          ),
          const Divider(height: 16),

          // Window D3
          _buildDutyWindowRow(
            'D3',
            _d3Enabled,
            _d3StartH,
            _d3StartM,
            _d3EndH,
            _d3EndM,
            (en) => setState(() => _d3Enabled = en),
            (sh, sm, eh, em) {
              setState(() {
                _d3StartH = sh;
                _d3StartM = sm;
                _d3EndH = eh;
                _d3EndM = em;
              });
            },
          ),
        ],
      ),
    );
  }

  int _sliderValue(
    TextEditingController controller,
    int fallback,
    int min,
    int max,
  ) {
    final value = int.tryParse(controller.text) ?? fallback;
    return value.clamp(min, max).toInt();
  }

  Widget _buildSliderSetting({
    required String label,
    required int value,
    required int min,
    required int max,
    required int divisions,
    required String suffix,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
              '$value $suffix',
              style: const TextStyle(color: AppColors.primary),
            ),
          ],
        ),
        Slider(
          value: value.toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: divisions,
          label: '$value $suffix',
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildDurationSetting({
    required String label,
    required TextEditingController controller,
    required int minimumSeconds,
  }) {
    final totalSeconds = _sliderValue(controller, minimumSeconds, 0, 3600);
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;

    void updateDuration({int? updatedMinutes, int? updatedSeconds}) {
      final nextMinutes = updatedMinutes ?? minutes;
      final nextSeconds = updatedSeconds ?? seconds;
      final total = (nextMinutes * 60) + nextSeconds;
      controller.text = total.clamp(minimumSeconds, 3600).toString();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(
              '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}',
              style: const TextStyle(color: AppColors.primary),
            ),
          ],
        ),
        Text('Minutes: $minutes', style: const TextStyle(fontSize: 12)),
        Slider(
          value: minutes.toDouble(),
          min: 0,
          max: 60,
          divisions: 60,
          onChanged: (value) =>
              setState(() => updateDuration(updatedMinutes: value.round())),
        ),
        Text('Seconds: $seconds', style: const TextStyle(fontSize: 12)),
        if (minutes < 60)
          Slider(
            value: seconds.toDouble(),
            min: 0,
            max: 59,
            divisions: 59,
            onChanged: (value) =>
                setState(() => updateDuration(updatedSeconds: value.round())),
          )
        else
          const Text('60 minutes is the maximum duration.'),
      ],
    );
  }

  Widget _buildDutyWindowRow(
    String label,
    bool enabled,
    int sh,
    int sm,
    int eh,
    int em,
    ValueChanged<bool> onToggle,
    void Function(int, int, int, int) onTimeChanged,
  ) {
    final startTimeStr =
        '${sh.toString().padLeft(2, '0')}:${sm.toString().padLeft(2, '0')}';
    final endTimeStr =
        '${eh.toString().padLeft(2, '0')}:${em.toString().padLeft(2, '0')}';

    return Row(
      children: [
        Switch(
          value: enabled,
          activeThumbColor: AppColors.primary,
          onChanged: onToggle,
        ),
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
        const Spacer(),
        OutlinedButton(
          onPressed: enabled
              ? () async {
                  final pickedStart = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: sh, minute: sm),
                  );
                  if (pickedStart == null || !mounted) return;
                  final pickedEnd = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: eh, minute: em),
                  );
                  if (pickedEnd == null || !mounted) return;
                  onTimeChanged(
                    pickedStart.hour,
                    pickedStart.minute,
                    pickedEnd.hour,
                    pickedEnd.minute,
                  );
                }
              : null,
          child: Text(
            '$startTimeStr - $endTimeStr',
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _buildTelemetryBlock({
    required String label,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Column(
      children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
        ),
      ],
    );
  }

  Widget _buildStatusValue(String label, String value) {
    return SizedBox(
      width: 140,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  // --- Handlers ---
  Future<void> _handleRefresh() async {
    setState(() => _isRefreshing = true);
    try {
      final status = await context.read<DeviceProvider>().requestBleStatus();
      _populateFromBleStatus(status, overwrite: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Status refreshed via BLE (GET).'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Refresh error: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _handleSyncRtc() async {
    setState(() => _isSyncingRtc = true);
    try {
      final status = await context.read<DeviceProvider>().syncBleRtc();
      _populateFromBleStatus(status);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('RTC synchronized to phone UTC time!'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('RTC sync failed: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncingRtc = false);
    }
  }

  Future<void> _handleApplyConfiguration() async {
    final sec = int.tryParse(_recordSecController.text.trim());
    if (sec == null || sec < 1 || sec > 3600) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Recording seconds must be 1–3600.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }
    final playSec = int.tryParse(_playSecController.text.trim());
    final playRep = int.tryParse(_playRepController.text.trim());
    final playVol = int.tryParse(_playVolController.text.trim());

    if (playSec == null ||
        playRep == null ||
        playVol == null ||
        playSec < 0 ||
        playSec > 3600 ||
        playRep < 0 ||
        playRep > 10 ||
        playVol < 0 ||
        playVol > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Invalid parameters (Duration 0–3600s, Rep 0–10, Vol 0–100%).',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    setState(() => _isApplyingConfiguration = true);
    try {
      final provider = context.read<DeviceProvider>();
      final filterStatus =
          provider.latestBleStatus ?? widget.device.localBleStatus;
      final status = await provider.applyBleNvsConfiguration(
        recordSeconds: sec,
        sampleRateHz: _sampleRateHz,
        filterEnabled: filterStatus?.filterEnabled ?? false,
        filterHighPassHz: filterStatus?.filterHighPassHz ?? 0,
        filterLowPassHz: filterStatus?.filterLowPassHz ?? 0,
        playbackEnabled: _playEnabled,
        playbackSeconds: playSec,
        playbackRepetitions: playRep,
        playbackVolume: playVol,
        dutyWindows: _dutyWindowsPayload(),
      );
      await provider.saveLastBleConfiguration({
        'type': 'localBleConfiguration',
        'recording': {'durationSeconds': sec, 'sampleRateHz': _sampleRateHz},
        'playback': {
          'enabled': _playEnabled,
          'durationSeconds': playSec,
          'repetitions': playRep,
          'volume': playVol,
        },
        'dutyWindows': _dutyWindowsPayload(),
      });
      _populateFromBleStatus(status, overwrite: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('All settings applied to ARU NVS.'),
            backgroundColor: AppColors.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Configuration apply failed: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isApplyingConfiguration = false);
    }
  }

  Map<String, Map<String, dynamic>> _dutyWindowsPayload() => {
    'D1': _dutyWindowPayload(
      _d1Enabled,
      _d1StartH,
      _d1StartM,
      _d1EndH,
      _d1EndM,
    ),
    'D2': _dutyWindowPayload(
      _d2Enabled,
      _d2StartH,
      _d2StartM,
      _d2EndH,
      _d2EndM,
    ),
    'D3': _dutyWindowPayload(
      _d3Enabled,
      _d3StartH,
      _d3StartM,
      _d3EndH,
      _d3EndM,
    ),
  };

  Map<String, dynamic> _dutyWindowPayload(
    bool enabled,
    int startHour,
    int startMinute,
    int endHour,
    int endMinute,
  ) => {
    'enabled': enabled,
    'startHour': startHour,
    'startMinute': startMinute,
    'endHour': endHour,
    'endMinute': endMinute,
  };
}
