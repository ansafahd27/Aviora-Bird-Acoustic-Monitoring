import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../models/aru_ble_status.dart';
import '../../models/aru_configuration.dart';
import '../../models/aru_device.dart';
import '../../models/base_station.dart';
import '../../models/recording_config.dart';
import '../../providers/base_station_provider.dart';
import '../../providers/device_provider.dart';
import '../../providers/session_provider.dart';

enum ConfigurationTransport { ble, firebase }

enum FirebaseCommandStage {
  idle,
  pending,
  processing,
  delivered,
  applied,
  failed,
}

class AruConfigurationScreen extends StatefulWidget {
  const AruConfigurationScreen({
    super.key,
    required this.device,
    this.embedded = false,
  });

  final AruDevice device;
  final bool embedded;

  @override
  State<AruConfigurationScreen> createState() => _AruConfigurationScreenState();
}

class _AruConfigurationScreenState extends State<AruConfigurationScreen> {
  late final DeviceProvider _deviceProvider;
  late AruConfiguration _configuration;
  late AruConfiguration _initialConfiguration;
  ConfigurationTransport _transport = ConfigurationTransport.ble;
  String? _baseStationId;
  late String _targetDeviceId;
  bool _isApplying = false;
  bool _isRefreshing = false;
  String? _progress;
  FirebaseCommandStage _commandStage = FirebaseCommandStage.idle;

  final _playDuration = TextEditingController();
  final _recordDuration = TextEditingController();
  final _playRepetitions = TextEditingController();
  final _playVolume = TextEditingController();
  final _highPassHz = TextEditingController();
  final _lowPassHz = TextEditingController();

  @override
  void initState() {
    super.initState();
    _deviceProvider = context.read<DeviceProvider>();
    _targetDeviceId = widget.device.id;
    _baseStationId = widget.device.baseStationId;
    _transport = widget.device.isBleConnected
        ? ConfigurationTransport.ble
        : ConfigurationTransport.firebase;

    final localStatus =
        context.read<DeviceProvider>().latestBleStatus ??
        widget.device.localBleStatus;
    _configuration = localStatus != null
        ? AruConfiguration.fromStatus(localStatus)
        : (widget.device.lastConfiguration != null
              ? AruConfiguration.fromJson(widget.device.lastConfiguration)
              : AruConfiguration.defaults());
    _initialConfiguration = _configuration;
    _syncControllers();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<DeviceProvider>();
      if (provider.isBleConnected &&
          provider.bleConnectedDevice?.id == widget.device.id) {
        _refreshBleStatus();
      }
    });
  }

  @override
  void dispose() {
    _playDuration.dispose();
    _recordDuration.dispose();
    _playRepetitions.dispose();
    _playVolume.dispose();
    _highPassHz.dispose();
    _lowPassHz.dispose();
    super.dispose();
  }

  void _syncControllers() {
    _recordDuration.text = '${_configuration.recordingDurationSeconds}';
    _playDuration.text = '${_configuration.playbackDurationSeconds}';
    _playRepetitions.text = '${_configuration.playbackRepetitions}';
    _playVolume.text = '${_configuration.playbackVolume}';
    _highPassHz.text = _configuration.highPassHz > 0
        ? '${_configuration.highPassHz}'
        : '';
    _lowPassHz.text = _configuration.lowPassHz > 0
        ? '${_configuration.lowPassHz}'
        : '';
  }

  void _update(AruConfiguration next) {
    setState(() => _configuration = next);
  }

  void _resetConfiguration() {
    setState(() {
      _configuration = _initialConfiguration;
      _syncControllers();
    });
    _showMessage('Configuration reset to last saved values.', false);
  }

  Future<void> _refreshBleStatus() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);
    try {
      final status = await context.read<DeviceProvider>().requestBleStatus();
      if (!mounted) return;
      final loaded = AruConfiguration.fromStatus(status);
      setState(() {
        _configuration = loaded;
        _initialConfiguration = loaded;
        _syncControllers();
      });
    } catch (e) {
      if (mounted) _showMessage('Could not load ARU status: $e', true);
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _syncRtc() async {
    try {
      final status = await context.read<DeviceProvider>().syncBleRtc();
      if (!mounted) return;
      final loaded = AruConfiguration.fromStatus(status);
      setState(() {
        _configuration = loaded;
        _initialConfiguration = loaded;
        _syncControllers();
      });
      _showMessage('RTC time synchronised with device.', false);
    } catch (e) {
      if (mounted) _showMessage('RTC sync failed: $e', true);
    }
  }

  Future<void> _triggerTestPlayback() async {
    try {
      await context.read<DeviceProvider>().setBlePlaybackEnabled(true);
      if (mounted) _showMessage('Test playback enabled.', false);
    } catch (e) {
      if (mounted) _showMessage('Test playback failed: $e', true);
    }
  }

  Future<void> _apply() async {
    if (_isApplying) return;
    final recordSeconds = int.tryParse(_recordDuration.text);
    if (recordSeconds == null) {
      _showMessage('Enter a recording duration in seconds.', true);
      return;
    }
    final updated = _configuration.copyWith(
      recordingDurationSeconds: recordSeconds,
      playbackDurationSeconds: int.tryParse(_playDuration.text),
      playbackRepetitions: int.tryParse(_playRepetitions.text),
      playbackVolume: int.tryParse(_playVolume.text),
    );
    final errors = ConfigurationValidator.validate(updated);
    if (errors.isNotEmpty) {
      _showMessage(errors.first, true);
      return;
    }

    final targetId = _transport == ConfigurationTransport.ble
        ? widget.device.id
        : _targetDeviceId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Apply configuration?'),
        content: Text(
          'Apply these settings to $targetId via '
          '${_transport == ConfigurationTransport.ble ? 'Direct BLE' : 'Firebase (Base Station)'}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _configuration = updated;
      _isApplying = true;
      _progress = 'Starting configuration update…';
      _commandStage = FirebaseCommandStage.idle;
    });

    final commandId = 'CFG_${DateTime.now().microsecondsSinceEpoch}';
    final requestedAt = DateTime.now().millisecondsSinceEpoch;
    final configuration = updated.toJson();
    final transport = _transport.name;
    final commandBaseId = _transport == ConfigurationTransport.firebase
        ? _baseStationId
        : null;
    var commandApplied = false;
    try {
      await _saveConfigurationCommand(
        deviceId: targetId,
        commandId: commandId,
        transport: transport,
        status: 'pending',
        requestedAt: requestedAt,
        configuration: configuration,
        baseStationId: commandBaseId,
        message: 'Configuration command created.',
      );

      if (_transport == ConfigurationTransport.ble) {
        await _saveConfigurationCommand(
          deviceId: targetId,
          commandId: commandId,
          transport: transport,
          status: 'processing',
          requestedAt: requestedAt,
          configuration: configuration,
          message: 'Sending configuration over BLE.',
        );
        final appliedStatus = await _applyBle(updated);
        commandApplied = true;
        await _saveConfigurationCommand(
          deviceId: targetId,
          commandId: commandId,
          transport: transport,
          status: 'applied',
          requestedAt: requestedAt,
          configuration: configuration,
          configVersion: appliedStatus.configVersion,
          message: 'ARU acknowledged the configuration.',
        );
        await _deviceProvider.saveLastBleConfiguration({
          'type': 'aruConfiguration',
          ...configuration,
          'transport': 'ble',
        }, deviceId: targetId);
      } else {
        final statuses = await _applyFirebase(
          updated,
          targetId,
          commandId: commandId,
          requestedAt: requestedAt,
          configuration: configuration,
        );
        commandApplied = true;
        await _saveConfigurationCommand(
          deviceId: targetId,
          commandId: commandId,
          transport: transport,
          status: 'applied',
          requestedAt: requestedAt,
          configuration: configuration,
          baseStationId: commandBaseId,
          message: 'Base Station reported the configuration applied.',
        );
        await _deviceProvider.saveLastBleConfiguration({
          'type': 'aruConfiguration',
          ...configuration,
          'transport': 'firebase',
          'baseStationId': commandBaseId,
          'statuses': statuses,
        }, deviceId: targetId);
      }
      if (mounted) {
        _initialConfiguration = updated;
        _showMessage('Configuration applied successfully.', false);
      }
    } catch (e) {
      final finalStatus =
          commandApplied || _commandStage == FirebaseCommandStage.applied
          ? 'applied'
          : switch (_commandStage) {
              FirebaseCommandStage.pending => 'pending',
              FirebaseCommandStage.processing => 'processing',
              FirebaseCommandStage.delivered => 'delivered',
              FirebaseCommandStage.failed => 'failed',
              FirebaseCommandStage.idle => 'failed',
              FirebaseCommandStage.applied => 'applied',
            };
      final applied = finalStatus == 'applied';
      var commandMessage = applied
          ? 'Configuration was applied, but saving its final record failed: $e'
          : e.toString();
      try {
        await _saveConfigurationCommand(
          deviceId: targetId,
          commandId: commandId,
          transport: transport,
          status: finalStatus,
          requestedAt: requestedAt,
          configuration: configuration,
          baseStationId: commandBaseId,
          message: commandMessage,
        );
      } catch (historyError) {
        commandMessage =
            '$commandMessage\nCould not persist command status: $historyError';
      }
      if (mounted) {
        setState(
          () => _commandStage = applied
              ? FirebaseCommandStage.applied
              : FirebaseCommandStage.failed,
        );
        _showMessage(commandMessage, true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isApplying = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _saveConfigurationCommand({
    required String deviceId,
    required String commandId,
    required String transport,
    required String status,
    required int requestedAt,
    required Map<String, dynamic> configuration,
    String? baseStationId,
    String? message,
    int? configVersion,
  }) => _deviceProvider.saveAruConfigurationCommand(
    deviceId: deviceId,
    commandId: commandId,
    transport: transport,
    status: status,
    requestedAt: requestedAt,
    configuration: configuration,
    baseStationId: baseStationId,
    message: message,
    configVersion: configVersion,
  );

  Future<AruBleStatus> _applyBle(AruConfiguration config) async {
    final provider = _deviceProvider;
    if (!provider.isBleConnected ||
        provider.bleConnectedDevice?.id != widget.device.id) {
      throw StateError(
        'Connect to ${widget.device.id} over BLE before applying configuration.',
      );
    }

    if (mounted) setState(() => _progress = 'Sending configuration…');
    final dutyMap = <String, Map<String, dynamic>>{
      for (final entry in config.dutyWindows.entries)
        entry.key: {
          'enabled': entry.value.enabled,
          'startHour': entry.value.startHour,
          'startMinute': entry.value.startMinute,
          'endHour': entry.value.endHour,
          'endMinute': entry.value.endMinute,
        },
    };
    final status = await provider.applyBleNvsConfiguration(
      recordSeconds: config.recordingDurationSeconds,
      sampleRateHz: config.sampleRateHz,
      filterEnabled: config.filterEnabled,
      filterHighPassHz: config.highPassHz,
      filterLowPassHz: config.lowPassHz,
      playbackEnabled: config.playbackEnabled,
      playbackSeconds: config.playbackDurationSeconds,
      playbackRepetitions: config.playbackRepetitions,
      playbackVolume: config.playbackVolume,
      dutyWindows: dutyMap,
    );
    return status;
  }

  Future<List<String>> _applyFirebase(
    AruConfiguration config,
    String deviceId, {
    required String commandId,
    required int requestedAt,
    required Map<String, dynamic> configuration,
  }) async {
    final session = context.read<SessionProvider>().session;
    final baseStationProvider = context.read<BaseStationProvider>();
    final baseId = _baseStationId;
    if (session == null || session.organizationId.isEmpty) {
      throw StateError('No active organization session.');
    }
    if (baseId == null || baseId.isEmpty) {
      throw StateError('Select a Base Station before sending configuration.');
    }

    setState(() {
      _progress = 'Submitting command to Base Station…';
      _commandStage = FirebaseCommandStage.pending;
    });

    final command = '$deviceId|CNG|${config.toPayload()}';
    final statuses = <String>[];
    var reachedApplied = false;
    await for (final status in baseStationProvider.sendCommand(
      baseId: baseId,
      command: command,
      requestedBy: session.accountId,
    )) {
      statuses.add(status);
      final upper = status.toUpperCase();
      final stage = _configurationCommandStatus(upper);
      if (mounted) {
        setState(() {
          _progress = 'Base Station: $status';
          if (stage == 'pending') {
            _commandStage = FirebaseCommandStage.pending;
          } else if (stage == 'processing') {
            _commandStage = FirebaseCommandStage.processing;
          } else if (stage == 'delivered') {
            _commandStage = FirebaseCommandStage.delivered;
          } else if (stage == 'applied') {
            _commandStage = FirebaseCommandStage.applied;
          } else if (stage == 'failed') {
            _commandStage = FirebaseCommandStage.failed;
          }
        });
      }
      await _saveConfigurationCommand(
        deviceId: deviceId,
        commandId: commandId,
        transport: ConfigurationTransport.firebase.name,
        status: stage,
        requestedAt: requestedAt,
        configuration: configuration,
        baseStationId: baseId,
        message: status,
      );
      if (stage == 'failed') {
        throw StateError('Base Station rejected configuration ($status).');
      }
      if (stage == 'applied') {
        reachedApplied = true;
        break;
      }
    }

    if (!reachedApplied) {
      throw StateError(
        'Base Station command ended before the ARU reported the configuration applied.',
      );
    }
    return statuses;
  }

  String _configurationCommandStatus(String status) {
    if (status == 'PENDING' || status == 'QUEUED') return 'pending';
    if (status == 'PROCESSING' || status == 'SENT') return 'processing';
    if (status == 'DELIVERED' || status == 'ACKNOWLEDGED') return 'delivered';
    if (status == 'COMPLETED' || status == 'EXECUTED' || status == 'APPLIED') {
      return 'applied';
    }
    if (status == 'FAILED' || status == 'ERROR' || status == 'REJECTED') {
      return 'failed';
    }
    return status.toLowerCase();
  }

  void _showMessage(String message, bool isError) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppColors.danger : AppColors.success,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final deviceProvider = context.watch<DeviceProvider>();
    final baseStations = context.watch<BaseStationProvider>().baseStations;
    final isBleConnected =
        deviceProvider.isBleConnected &&
        deviceProvider.bleConnectedDevice?.id == widget.device.id;

    final body = ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        _buildTransportToggle(),
        const SizedBox(height: AppSpacing.md),
        if (_transport == ConfigurationTransport.ble)
          _buildBleHeaderCard(isBleConnected, deviceProvider.latestBleStatus)
        else
          _buildFirebaseHeaderCard(baseStations, deviceProvider.devices),
        const SizedBox(height: AppSpacing.md),
        _buildRecordingSection(),
        const SizedBox(height: AppSpacing.md),
        _buildPlaybackSection(),
        const SizedBox(height: AppSpacing.md),
        _buildFilterSection(),
        const SizedBox(height: AppSpacing.md),
        _buildDutySection(),
        const SizedBox(height: AppSpacing.md),
        if (_progress != null) ...[
          Text(
            _progress!,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
          const SizedBox(height: AppSpacing.md),
        ],
        _buildActionButtons(),
      ],
    );

    final hasMaterialLocalizations =
        Localizations.of<MaterialLocalizations>(
          context,
          MaterialLocalizations,
        ) !=
        null;

    final localizedBody = hasMaterialLocalizations
        ? body
        : Localizations.override(
            context: context,
            delegates: const [
              DefaultMaterialLocalizations.delegate,
              DefaultWidgetsLocalizations.delegate,
            ],
            child: body,
          );

    final themedChild = Theme(
      data: Theme.of(context).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          primary: AppColors.primary,
        ),
      ),
      child: localizedBody,
    );

    if (widget.embedded) {
      return Material(type: MaterialType.transparency, child: themedChild);
    }
    return Scaffold(
      appBar: AppBar(title: Text('Configure ${widget.device.name}')),
      body: themedChild,
    );
  }

  Widget _buildTransportToggle() {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SegmentedButton<ConfigurationTransport>(
        segments: const [
          ButtonSegment(
            value: ConfigurationTransport.ble,
            icon: Icon(Icons.bluetooth),
            label: Text('BLE (Direct)'),
          ),
          ButtonSegment(
            value: ConfigurationTransport.firebase,
            icon: Icon(Icons.cloud_outlined),
            label: Text('Firebase (Base Station)'),
          ),
        ],
        selected: {_transport},
        onSelectionChanged: (selection) {
          setState(() => _transport = selection.first);
        },
      ),
    );
  }

  Widget _buildBleHeaderCard(bool isBleConnected, AruBleStatus? status) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isBleConnected
                      ? Icons.bluetooth_connected
                      : Icons.bluetooth_disabled,
                  color: isBleConnected ? AppColors.success : AppColors.danger,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isBleConnected
                        ? 'Connected to ${widget.device.id}'
                        : 'Not connected via BLE',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (_isRefreshing)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            if (status != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border, width: 0.8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Running on ARU (Config v${status.configVersion ?? '--'})',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Battery: ${status.batteryPercent ?? '--'}% (${status.batteryVoltage != null ? '${status.batteryVoltage!.toStringAsFixed(2)}V' : '--'})  •  SD Free: ${status.sdFreePercent ?? '--'}%',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Rec: ${status.recordSec ?? '--'}s @ ${status.sampleRateHz ?? '--'} Hz (${status.recordingState == true ? 'Active' : 'Idle'})',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Play: ${status.playEnabled == true ? 'On' : 'Off'} (${status.playSec ?? '--'}s, ${status.playRep ?? '--'}x, Vol ${status.playVol ?? '--'}%) • File: ${status.playbackFile ?? '--'}',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: isBleConnected ? _refreshBleStatus : null,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Refresh Status'),
                ),
                OutlinedButton.icon(
                  onPressed: isBleConnected ? _syncRtc : null,
                  icon: const Icon(Icons.access_time, size: 18),
                  label: const Text('Sync RTC'),
                ),
                OutlinedButton.icon(
                  onPressed: isBleConnected ? _triggerTestPlayback : null,
                  icon: const Icon(Icons.volume_up, size: 18),
                  label: const Text('Test Playback'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFirebaseHeaderCard(
    List<BaseStation> baseStations,
    List<AruDevice> allDevices,
  ) {
    final assignedArus = _baseStationId == null
        ? allDevices
        : allDevices.where((d) => d.baseStationId == _baseStationId).toList();
    final aruItems = assignedArus.isEmpty ? [widget.device] : assignedArus;
    if (!aruItems.any((d) => d.id == _targetDeviceId)) {
      _targetDeviceId = aruItems.first.id;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: baseStations.any((b) => b.id == _baseStationId)
                  ? _baseStationId
                  : null,
              decoration: const InputDecoration(
                labelText: 'Base Station',
                border: OutlineInputBorder(),
              ),
              items: baseStations
                  .map(
                    (b) => DropdownMenuItem(
                      value: b.id,
                      child: Text(
                        '${b.name} (${b.id})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) => setState(() => _baseStationId = val),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _targetDeviceId,
              decoration: const InputDecoration(
                labelText: 'Target ARU',
                border: OutlineInputBorder(),
              ),
              items: aruItems
                  .map(
                    (d) => DropdownMenuItem(
                      value: d.id,
                      child: Text(
                        '${d.name} (${d.id})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _targetDeviceId = val);
              },
            ),
            if (_commandStage != FirebaseCommandStage.idle) ...[
              const SizedBox(height: 12),
              _buildCommandStageChip(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCommandStageChip() {
    final (label, color) = switch (_commandStage) {
      FirebaseCommandStage.idle => ('Idle', AppColors.textSecondary),
      FirebaseCommandStage.pending => ('Pending', AppColors.warning),
      FirebaseCommandStage.processing => ('Processing', AppColors.info),
      FirebaseCommandStage.delivered => ('Delivered to ARU', AppColors.info),
      FirebaseCommandStage.applied => ('Applied by ARU', AppColors.success),
      FirebaseCommandStage.failed => ('Failed', AppColors.danger),
    };
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        const Text('Command Status:', style: TextStyle(fontSize: 13)),
        Chip(
          label: Text(label, style: TextStyle(color: color, fontSize: 12)),
          backgroundColor: color.withValues(alpha: 0.12),
          side: BorderSide.none,
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }

  Widget _buildRecordingSection() {
    final enabled = _configuration.recordingEnabled;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Recording',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              value: enabled,
              onChanged: (val) =>
                  _update(_configuration.copyWith(recordingEnabled: val)),
            ),
            Opacity(
              opacity: enabled ? 1.0 : 0.45,
              child: IgnorePointer(
                ignoring: !enabled,
                child: Column(
                  children: [
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [30, 45, 60].map((seconds) {
                          return ChoiceChip(
                            label: Text('${seconds}s'),
                            selected:
                                _configuration.recordingDurationSeconds ==
                                seconds,
                            onSelected: (selected) {
                              if (!selected) return;
                              _recordDuration.text = '$seconds';
                              _update(
                                _configuration.copyWith(
                                  recordingDurationSeconds: seconds,
                                ),
                              );
                            },
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _recordDuration,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Recording duration (seconds)',
                        helperText: 'Enter 1–3600 seconds, up to 1 hour',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) {
                        final seconds = int.tryParse(value);
                        if (seconds != null) {
                          _update(
                            _configuration.copyWith(
                              recordingDurationSeconds: seconds,
                            ),
                          );
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: _configuration.recordingIntervalSeconds,
                      decoration: const InputDecoration(
                        labelText: 'Recording Interval',
                        border: OutlineInputBorder(),
                      ),
                      items:
                          ({
                                ...RecordingConfig.supportedIntervals,
                                _configuration.recordingIntervalSeconds,
                              }.toList()..sort())
                              .map(
                                (s) => DropdownMenuItem(
                                  value: s,
                                  child: Text(
                                    s == 0 ? 'Continuous (0s)' : '${s}s',
                                  ),
                                ),
                              )
                              .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          _update(
                            _configuration.copyWith(
                              recordingIntervalSeconds: val,
                            ),
                          );
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: _configuration.sampleRateHz,
                      decoration: const InputDecoration(
                        labelText: 'Sample Rate',
                        border: OutlineInputBorder(),
                      ),
                      items: RecordingConfig.supportedSampleRates
                          .map(
                            (hz) => DropdownMenuItem(
                              value: hz,
                              child: Text(_sampleRateLabel(hz)),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          _update(_configuration.copyWith(sampleRateHz: val));
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _sampleRateLabel(int rate) => switch (rate) {
    16000 => '16,000 Hz (16 kHz)',
    32000 => '32,000 Hz (32 kHz)',
    44100 => '44,100 Hz (44.1 kHz)',
    48000 => '48,000 Hz (48 kHz)',
    _ => '$rate Hz',
  };

  Widget _buildPlaybackSection() {
    final enabled = _configuration.playbackEnabled;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Playback',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              value: enabled,
              onChanged: (val) =>
                  _update(_configuration.copyWith(playbackEnabled: val)),
            ),
            Opacity(
              opacity: enabled ? 1.0 : 0.45,
              child: IgnorePointer(
                ignoring: !enabled,
                child: Column(
                  children: [
                    const SizedBox(height: 8),
                    TextField(
                      controller: _playDuration,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Playback Duration (s)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _playRepetitions,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Repetitions (0–10)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _playVolume,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Volume (0–100%)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterSection() {
    final enabled = _configuration.filterEnabled;
    final nyquist = _configuration.sampleRateHz ~/ 2;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.graphic_eq, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Digital Audio Filter (Butterworth Band-Pass)',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                ),
                Switch(
                  value: enabled,
                  onChanged: (val) =>
                      _update(_configuration.copyWith(filterEnabled: val)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Configured on ARU firmware (0 < HPF < LPF < $nyquist Hz Nyquist).',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _highPassHz,
                    enabled: enabled,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'High-Pass (Hz)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (val) {
                      final parsed = int.tryParse(val);
                      if (parsed != null) {
                        _update(_configuration.copyWith(highPassHz: parsed));
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _lowPassHz,
                    enabled: enabled,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Low-Pass (Hz)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (val) {
                      final parsed = int.tryParse(val);
                      if (parsed != null) {
                        _update(_configuration.copyWith(lowPassHz: parsed));
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _configuration.gainMultiplier,
              decoration: const InputDecoration(
                labelText: 'Filter Gain',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 1, child: Text('1× (0 dB)')),
                DropdownMenuItem(value: 2, child: Text('2× (+6.02 dB)')),
                DropdownMenuItem(value: 4, child: Text('4× (+12.04 dB)')),
              ],
              onChanged: enabled
                  ? (val) {
                      if (val != null) {
                        _update(_configuration.copyWith(gainMultiplier: val));
                      }
                    }
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDutySection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Duty Windows',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            ),
            const SizedBox(height: 8),
            for (final entry in _configuration.dutyWindows.entries)
              _buildDutyWindowRow(entry.key, entry.value),
          ],
        ),
      ),
    );
  }

  Widget _buildDutyWindowRow(String key, AruDutyConfiguration window) {
    String fmt(int h, int m) =>
        '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

    Future<void> pickTime(bool isStart) async {
      final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(
          hour: isStart ? window.startHour : window.endHour,
          minute: isStart ? window.startMinute : window.endMinute,
        ),
      );
      if (picked == null) return;
      final updatedWindows = Map<String, AruDutyConfiguration>.from(
        _configuration.dutyWindows,
      );
      updatedWindows[key] = AruDutyConfiguration(
        enabled: window.enabled,
        startHour: isStart ? picked.hour : window.startHour,
        startMinute: isStart ? picked.minute : window.startMinute,
        endHour: isStart ? window.endHour : picked.hour,
        endMinute: isStart ? window.endMinute : picked.minute,
      );
      _update(_configuration.copyWith(dutyWindows: updatedWindows));
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: window.enabled
            ? AppColors.primarySoft.withValues(alpha: 0.45)
            : AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: window.enabled ? AppColors.primary : AppColors.border,
          width: 0.8,
        ),
      ),
      child: Row(
        children: [
          Switch.adaptive(
            value: window.enabled,
            onChanged: (val) {
              final updatedWindows = Map<String, AruDutyConfiguration>.from(
                _configuration.dutyWindows,
              );
              updatedWindows[key] = AruDutyConfiguration(
                enabled: val,
                startHour: window.startHour,
                startMinute: window.startMinute,
                endHour: window.endHour,
                endMinute: window.endMinute,
              );
              _update(_configuration.copyWith(dutyWindows: updatedWindows));
            },
          ),
          const SizedBox(width: 4),
          Text(key, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: window.enabled ? () => pickTime(true) : null,
                  child: Text(fmt(window.startHour, window.startMinute)),
                ),
                const Text('–', style: TextStyle(fontSize: 13)),
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: window.enabled ? () => pickTime(false) : null,
                  child: Text(fmt(window.endHour, window.endMinute)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _isApplying ? null : _resetConfiguration,
            child: const Text('Reset'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: FilledButton(
            onPressed: _isApplying ? null : _apply,
            child: Text(_isApplying ? 'Applying…' : 'Save & Apply'),
          ),
        ),
      ],
    );
  }
}
