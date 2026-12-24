import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/aru_device.dart';
import '../../models/aru_file_entry.dart';
import '../../models/sd_card_info.dart';
import '../../providers/device_provider.dart';
import '../../providers/recordings_provider.dart';
import '../../services/ble/aru_ble_nus_client.dart';
import '../../services/ble/aru_password_store.dart';
import '../audio_playback/audio_playback_control_screen.dart';
import '../ble_scan/ble_scan_screen.dart';

class AruSdCardBrowserScreen extends StatefulWidget {
  const AruSdCardBrowserScreen({super.key, required this.device});

  final AruDevice device;

  @override
  State<AruSdCardBrowserScreen> createState() => _AruSdCardBrowserScreenState();
}

class _AruSdCardBrowserScreenState extends State<AruSdCardBrowserScreen> {
  final TextEditingController _passwordController = TextEditingController(
    text: AruPasswordStore.defaultPassword,
  );
  bool _obscurePassword = true;
  bool _isAuthenticating = false;
  String? _authMessage;
  AruBleNusClient? _loadedClient;

  @override
  void initState() {
    super.initState();
    _loadSavedPassword();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncNusClientAndLoad();
    });
  }

  Future<void> _loadSavedPassword() async {
    final password =
        await AruPasswordStore.read(widget.device.id) ??
        (widget.device.bleRemoteId == null
            ? null
            : await AruPasswordStore.read(widget.device.bleRemoteId!));
    if (!mounted || password == null || password.isEmpty) return;
    _passwordController.text = password;
  }

  void _syncNusClientAndLoad() {
    final devProvider = context.read<DeviceProvider>();
    final recProvider = context.read<RecordingsProvider>();
    final nusClient = devProvider.nusClient;

    if (nusClient != null) {
      recProvider.attachNusClient(nusClient);
      if (nusClient.authState == AruNusAuthState.authenticated) {
        _loadedClient = nusClient;
        recProvider.loadSdCardRecordings(widget.device.id);
      }
    }
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _authenticate(AruBleNusClient client) async {
    final pwd = _passwordController.text.trim();
    if (pwd.isEmpty) {
      setState(() => _authMessage = 'Please enter the device password.');
      return;
    }

    setState(() {
      _isAuthenticating = true;
      _authMessage = null;
    });

    try {
      final state = await client.authenticate(pwd);
      if (!mounted) return;

      setState(() {
        _isAuthenticating = false;
      });

      if (state == AruNusAuthState.authenticated) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Device authenticated successfully!'),
            backgroundColor: AppColors.success,
          ),
        );
        context.read<RecordingsProvider>().loadSdCardRecordings(
          widget.device.id,
        );
      } else if (state == AruNusAuthState.authFailed) {
        setState(
          () => _authMessage = 'Incorrect device password. Check label on ARU.',
        );
      } else {
        setState(
          () => _authMessage = 'Authentication required by ARU firmware.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isAuthenticating = false;
        _authMessage = 'Authentication error: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final devProvider = context.watch<DeviceProvider>();
    final recProvider = context.watch<RecordingsProvider>();
    final nusClient = devProvider.nusClient;
    final isBleConnected = devProvider.isBleConnected;

    // Attach client
    if (nusClient != null) {
      recProvider.attachNusClient(nusClient);
      if (nusClient.authState == AruNusAuthState.authenticated &&
          _loadedClient != nusClient &&
          !recProvider.isLoading) {
        _loadedClient = nusClient;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            context.read<RecordingsProvider>().loadSdCardRecordings(
              widget.device.id,
            );
          }
        });
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text('SD Card – ${widget.device.name}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh SD Status & Files',
            onPressed: isBleConnected
                ? () {
                    recProvider.loadSdCardRecordings(widget.device.id);
                  }
                : null,
          ),
        ],
      ),
      body: !isBleConnected
          ? _buildNotConnectedView()
          : (nusClient != null &&
                nusClient.authState != AruNusAuthState.authenticated)
          ? _buildAuthenticationCard(nusClient)
          : _buildMainBrowser(recProvider),
    );
  }

  Widget _buildNotConnectedView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.bluetooth_disabled,
              size: 64,
              color: AppColors.textMuted,
            ),
            const SizedBox(height: AppSpacing.md),
            const Text(
              'ARU Not Connected via BLE',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: AppSpacing.xs),
            const Text(
              'Connect locally via Bluetooth Low Energy to manage the microSD card, browse recordings, and download audio.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const BleScanScreen()),
                );
              },
              icon: const Icon(Icons.bluetooth_searching),
              label: const Text('Connect to Aviora-ARU'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAuthenticationCard(AruBleNusClient client) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.lock_outline,
                      color: AppColors.primary,
                      size: 28,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Device Password Required',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'The ARU requires authentication before accessing the SD card filesystem. '
                  'Enter the password configured for this device (default: Aviora2026).',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  decoration: InputDecoration(
                    labelText: 'Device Password',
                    prefixIcon: const Icon(Icons.key),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (_authMessage != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _authMessage!,
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _isAuthenticating
                        ? null
                        : () => _authenticate(client),
                    child: _isAuthenticating
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Text('Authenticate & Unlock SD Card'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainBrowser(RecordingsProvider provider) {
    final sdInfo = provider.sdCardInfo;
    final currentPath = provider.currentDirectoryPath;
    final files = provider.currentDirectoryFiles;

    return RefreshIndicator(
      onRefresh: () async {
        await provider.loadSdCardRecordings(widget.device.id);
      },
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          // 1. SD Card Management UI Card
          _buildSdCardManagementCard(provider, sdInfo),
          const SizedBox(height: AppSpacing.md),

          // 2. Directory Navigation Header
          _buildDirectoryHeader(provider, currentPath),
          const SizedBox(height: AppSpacing.sm),

          // 3. File List Items
          if (provider.isLoading)
            const Padding(
              padding: EdgeInsets.all(32.0),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (files.isEmpty)
            Container(
              padding: const EdgeInsets.all(32),
              alignment: Alignment.center,
              child: const Column(
                children: [
                  Icon(Icons.folder_open, size: 48, color: AppColors.textMuted),
                  SizedBox(height: 8),
                  Text(
                    'Directory is empty',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
            )
          else
            ...files.map((file) => _buildFileEntryTile(provider, file)),
        ],
      ),
    );
  }

  Widget _buildSdCardManagementCard(
    RecordingsProvider provider,
    SdCardInfo? sdInfo,
  ) {
    final isAvailable = sdInfo?.isAvailable ?? false;
    final totalBytes = sdInfo?.totalBytes ?? 0;
    final usedBytes = sdInfo?.usedBytes ?? 0;
    final freeBytes = sdInfo?.freeBytes ?? 0;
    final usedFraction = sdInfo?.usedFraction ?? 0.0;
    final usedPercent = sdInfo?.usedPercent ?? 0;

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
                children: [
                  Icon(
                    Icons.sd_storage,
                    color: isAvailable ? AppColors.primary : AppColors.danger,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'MicroSD Card Management',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.refresh, size: 20),
                tooltip: 'Refresh SD Status (SD_STATUS)',
                onPressed: () => provider.refreshSdStatus(widget.device.id),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isAvailable
                      ? AppColors.successSoft
                      : AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Text(
                  isAvailable ? 'SD CARD AVAILABLE' : 'CARD NOT MOUNTED',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isAvailable ? AppColors.success : AppColors.danger,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                '$usedPercent% used',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          LinearProgressIndicator(
            value: usedFraction,
            minHeight: 8,
            backgroundColor: AppColors.surfaceAlt,
            color: usedFraction > 0.9 ? AppColors.danger : AppColors.primary,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildMetric('Total Capacity', Formatters.bytes(totalBytes)),
              _buildMetric('Used Capacity', Formatters.bytes(usedBytes)),
              _buildMetric('Free Capacity', Formatters.bytes(freeBytes)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
        ),
      ],
    );
  }

  Widget _buildDirectoryHeader(
    RecordingsProvider provider,
    String currentPath,
  ) {
    final isRoot = currentPath == '/' || currentPath.isEmpty;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          if (!isRoot)
            IconButton(
              icon: const Icon(Icons.arrow_upward, size: 20),
              tooltip: 'Go to parent folder',
              onPressed: () => provider.navigateUpDirectory(widget.device.id),
            ),
          const Icon(Icons.folder_open, size: 20, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Path: $currentPath',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFileEntryTile(RecordingsProvider provider, AruFileEntry file) {
    final progress = provider.downloadProgress[file.path];
    final isDownloading = progress != null;

    IconData icon;
    Color iconColor;

    if (file.isDirectory) {
      icon = Icons.folder;
      iconColor = AppColors.accent;
    } else if (file.isAudio) {
      icon = Icons.audiotrack;
      iconColor = AppColors.primary;
    } else if (file.isText) {
      icon = Icons.description;
      iconColor = Colors.orange;
    } else {
      icon = Icons.insert_drive_file;
      iconColor = AppColors.textMuted;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: ListTile(
        leading: Icon(icon, color: iconColor),
        title: Text(
          file.name,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
        subtitle: isDownloading
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  LinearProgressIndicator(value: progress),
                  const SizedBox(height: 2),
                  Text(
                    'Downloading binary chunks ${(progress * 100).toInt()}%...',
                    style: const TextStyle(
                      fontSize: 10,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              )
            : Text(
                file.isDirectory
                    ? 'Directory'
                    : '${file.fileType.name.toUpperCase()} · ${Formatters.bytes(file.sizeBytes)}',
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.textSecondary,
                ),
              ),
        trailing: file.isDirectory
            ? const Icon(Icons.chevron_right, color: AppColors.textMuted)
            : isDownloading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : IconButton(
                icon: const Icon(
                  Icons.download_rounded,
                  color: AppColors.primary,
                ),
                tooltip: 'Download file',
                onPressed: () async {
                  try {
                    final savedFile = await provider.downloadFileEntry(
                      aruId: widget.device.id,
                      fileEntry: file,
                    );
                    if (mounted && savedFile != null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Downloaded ${file.name} successfully!',
                          ),
                          backgroundColor: AppColors.success,
                          action: file.isAudio
                              ? SnackBarAction(
                                  label: 'Play Audio',
                                  textColor: Colors.white,
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            AudioPlaybackControlScreen(
                                              aruId: widget.device.id,
                                            ),
                                      ),
                                    );
                                  },
                                )
                              : null,
                        ),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Download failed: $e'),
                          backgroundColor: AppColors.danger,
                        ),
                      );
                    }
                  }
                },
              ),
        onTap: file.isDirectory
            ? () {
                provider.loadDirectory(
                  aruId: widget.device.id,
                  path: file.path,
                );
              }
            : null,
      ),
    );
  }
}
