import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../../models/aru_ble_status.dart';
import '../../models/aru_file_entry.dart';
import '../../models/sd_card_info.dart';

/// Authentication state for the v1.2.0 NUS protocol
enum AruNusAuthState {
  unauthenticated,
  authenticating,
  authenticated,
  authFailed,
  authRequired,
}

/// Download state for binary file transfers
class AruFileDownloadProgress {
  const AruFileDownloadProgress({
    required this.filePath,
    required this.totalBytes,
    required this.receivedBytes,
    required this.progressFraction,
    this.isCompleted = false,
    this.errorMessage,
    this.localSavedPath,
  });

  final String filePath;
  final int totalBytes;
  final int receivedBytes;
  final double progressFraction;
  final bool isCompleted;
  final String? errorMessage;
  final String? localSavedPath;
}

/// Service handling the v1.2.0 NUS JSON/Binary command protocol:
/// - AUTH: {"cmd":"AUTH","password":"..."} -> AUTH_OK / AUTH_FAILED / AUTH_REQUIRED
/// - SD_STATUS: {"cmd":"SD_STATUS"} -> SD Card usage & capacity
/// - LIST_FILES: {"cmd":"LIST_FILES","path":"/"} -> Directory listing (FILE_LIST_START, FILE_ENTRY, FILE_LIST_END)
/// - DOWNLOAD_FILE: {"cmd":"DOWNLOAD_FILE","path":"..."} -> FILE_START, binary chunk notifications, FILE_END
class AruBleNusClient {
  AruBleNusClient({
    required BluetoothDevice device,
    required BluetoothCharacteristic rxChar,
    required BluetoothCharacteristic txChar,
  }) : _device = device, // ignore: prefer_initializing_formals
       // ignore: prefer_initializing_formals
       _rxChar = rxChar,
       // ignore: prefer_initializing_formals
       _txChar = txChar {
    // ignore: prefer_initializing_formals
    _initListener();
  }

  final BluetoothDevice _device;
  final BluetoothCharacteristic _rxChar;
  final BluetoothCharacteristic _txChar;

  BluetoothDevice get device => _device;

  StreamSubscription<List<int>>? _txSubscription;

  // Command serialization lock chain
  Future<void> _lockChain = Future.value();

  // Authentication State
  AruNusAuthState _authState = AruNusAuthState.unauthenticated;
  final _authStateController = StreamController<AruNusAuthState>.broadcast();
  Stream<AruNusAuthState> get authStateStream => _authStateController.stream;
  AruNusAuthState get authState => _authState;

  // Pending line/response completers
  Completer<String>? _pendingAuthCompleter;
  Completer<String>? _pendingChangePasswordCompleter;
  Completer<String>? _pendingDeviceIdCompleter;
  Completer<SdCardInfo>? _pendingSdStatusCompleter;
  Completer<AruBleStatus>? _pendingStatusCompleter;
  Completer<bool>? _pendingSetIdentityCompleter;
  String? _pendingIdentityRequestId;
  Completer<bool>? _pendingSetBaseCompleter;
  Completer<int?>? _pendingSetConfigCompleter;
  Completer<Map<String, dynamic>>? _pendingSetAssignmentCompleter;
  Completer<Map<String, dynamic>>? _pendingGetInfoCompleter;
  Completer<Map<String, dynamic>>? _pendingResetIdentityCompleter;
  String? _pendingAssignmentRequestId;
  String? _pendingResetIdentityRequestId;

  // Pending file list completers
  Completer<List<AruFileEntry>>? _pendingFileListCompleter;
  List<AruFileEntry>? _currentFileListAccumulator;
  String _currentListingDir = '/';

  // Active Download State
  bool _isDownloading = false;
  String? _downloadingFilePath;
  int _downloadTotalSize = 0;
  int _downloadReceivedBytes = 0;
  RandomAccessFile? _downloadRaf;
  File? _downloadTempFile;
  File? _downloadTargetFile;
  Completer<File>? _downloadCompleter;
  final _downloadProgressController =
      StreamController<AruFileDownloadProgress>.broadcast();
  Stream<AruFileDownloadProgress> get downloadProgressStream =>
      _downloadProgressController.stream;

  // Stream controller for spontaneous or polled status updates
  final _statusController = StreamController<AruBleStatus>.broadcast();
  Stream<AruBleStatus> get statusStream => _statusController.stream;

  // Incoming text reassembly buffer for MTU chunks
  String _incomingTextBuffer = '';

  bool get isDownloading => _isDownloading;

  void _initListener() {
    _txSubscription?.cancel();
    _txSubscription = _txChar.onValueReceived.listen((bytes) {
      _handleIncomingPacket(bytes);
    });
  }

  void _handleIncomingPacket(List<int> bytes) {
    if (bytes.isEmpty) return;

    // Check if we are in active binary download and this packet is a binary payload
    if (_isDownloading && _downloadRaf != null) {
      // Binary packet: First 4 bytes = little-endian uint32 offset, remaining bytes = data
      // Check if it looks like FILE_END or error JSON first
      if (bytes.length >= 8) {
        final maybeStr = utf8.decode(bytes, allowMalformed: true).trim();
        if (maybeStr.contains('FILE_END') ||
            maybeStr.contains('DOWNLOAD_FAILED') ||
            maybeStr.contains('ERROR')) {
          _processTextMessage(maybeStr);
          return;
        }
      }

      if (bytes.length >= 4) {
        final byteData = ByteData.sublistView(Uint8List.fromList(bytes));
        final offset = byteData.getUint32(0, Endian.little);
        final chunkData = bytes.sublist(4);

        if (_downloadTotalSize == 0 ||
            offset + chunkData.length <= _downloadTotalSize) {
          _downloadRaf!.setPositionSync(offset);
          _downloadRaf!.writeFromSync(chunkData);
          _downloadReceivedBytes += chunkData.length;

          final fraction = _downloadTotalSize > 0
              ? (_downloadReceivedBytes / _downloadTotalSize).clamp(0.0, 1.0)
              : 0.0;

          _downloadProgressController.add(
            AruFileDownloadProgress(
              filePath: _downloadingFilePath ?? '',
              totalBytes: _downloadTotalSize,
              receivedBytes: _downloadReceivedBytes,
              progressFraction: fraction,
            ),
          );

          return;
        }
      }
    }

    // Default: text/JSON packet
    final fragment = utf8.decode(bytes, allowMalformed: true);
    // Firmware JSON responses can exceed the negotiated ATT payload and arrive
    // as multiple notifications. Accumulate until a complete JSON object is
    // available; legacy newline and semicolon responses remain supported.
    final candidate = '$_incomingTextBuffer$fragment';
    final text = candidate.trim();
    if (text.startsWith('{') && !text.endsWith('}')) {
      _incomingTextBuffer = candidate;
      return;
    }
    _incomingTextBuffer = '';
    if (text.isNotEmpty) {
      _processTextMessage(text);
    }
  }

  void _processTextMessage(String text) {
    debugPrint('NUS RX Text Notification: "$text"');

    // 1. Check Authentication responses
    if (text.startsWith('{') && text.endsWith('}')) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic> &&
            decoded['cmd']?.toString().toUpperCase() == 'AUTH') {
          final status = decoded['status']?.toString().toUpperCase();
          if (status == 'OK' || status == 'AUTHENTICATED') {
            _authState = AruNusAuthState.authenticated;
            _authStateController.add(_authState);
            if (_pendingAuthCompleter != null &&
                !_pendingAuthCompleter!.isCompleted) {
              _pendingAuthCompleter!.complete('AUTH_OK');
            }
            return;
          }
          if (status == 'FAILED' || status == 'ERROR') {
            _authState = AruNusAuthState.authFailed;
            _authStateController.add(_authState);
            if (_pendingAuthCompleter != null &&
                !_pendingAuthCompleter!.isCompleted) {
              _pendingAuthCompleter!.complete('AUTH_FAILED');
            }
            return;
          }
        }
      } catch (_) {}
    }

    if (text.startsWith('{') && text.endsWith('}')) {
      dynamic decoded;
      try {
        decoded = jsonDecode(text);
      } on FormatException {
        decoded = null;
      }
      if (decoded is Map) {
        final response = Map<String, dynamic>.from(decoded);
        final command = response['cmd']?.toString().toUpperCase();
        final responseType = response['type']?.toString().toUpperCase();
        final responseStatus = response['status']?.toString().toUpperCase();
        if (command == 'SET_BASE_RESP' ||
            responseType == 'SET_BASE_RESP' ||
            (command == 'SET_BASE' && responseStatus != null)) {
          final pending = _pendingSetBaseCompleter;
          if (pending != null && !pending.isCompleted) {
            if (responseStatus == 'OK') {
              pending.complete(true);
            } else {
              final error = response['error']?.toString();
              pending.completeError(
                StateError(
                  error != null && error.isNotEmpty
                      ? error
                      : 'ARU rejected Base assignment'
                            '${responseStatus == null ? '' : ' ($responseStatus)'}',
                ),
              );
            }
          }
          return;
        }
        if (responseType == 'IDENTITY_RESULT' ||
            command == 'SET_IDENTITY_RESP' ||
            (command == 'SET_IDENTITY' && responseStatus != null)) {
          final pending = _pendingSetIdentityCompleter;
          final responseRequestId = response['requestId']?.toString();
          if (pending != null &&
              !pending.isCompleted &&
              (responseRequestId == null ||
                  responseRequestId == _pendingIdentityRequestId)) {
            if (responseStatus == 'OK' ||
                responseStatus == 'SUCCESS' ||
                responseStatus == 'PROVISIONED') {
              pending.complete(true);
            } else {
              final error = response['error']?.toString();
              pending.completeError(
                StateError(
                  error != null && error.isNotEmpty
                      ? error
                      : 'ARU rejected identity provisioning'
                            '${responseStatus == null ? '' : ' ($responseStatus)'}',
                ),
              );
            }
          }
          return;
        }
        if (command == 'SET_ASSIGNMENT_RESP') {
          final pending = _pendingSetAssignmentCompleter;
          if (pending != null &&
              !pending.isCompleted &&
              response['requestId']?.toString() ==
                  _pendingAssignmentRequestId) {
            if (response['status']?.toString().toUpperCase() == 'OK') {
              pending.complete(response);
            } else {
              pending.completeError(
                StateError(
                  response['error']?.toString() ??
                      'ARU rejected LoRa assignment',
                ),
              );
            }
          }
          return;
        }
        if (command == 'RESET_IDENTITY_RESP') {
          final pending = _pendingResetIdentityCompleter;
          if (pending != null &&
              !pending.isCompleted &&
              response['requestId']?.toString() ==
                  _pendingResetIdentityRequestId) {
            pending.complete(response);
          }
          return;
        }
        if (command == 'GET_INFO' ||
            command == 'GET_INFO_RESP' ||
            responseType == 'GET_INFO' ||
            responseType == 'GET_INFO_RESP' ||
            responseType == 'GET_INFO_RESULT' ||
            response.containsKey('hardwareUid') ||
            response.containsKey('hardwareUID') ||
            response.containsKey('hardware_uid')) {
          final pending = _pendingGetInfoCompleter;
          if (pending != null && !pending.isCompleted) {
            pending.complete(response);
          }
          return;
        }
      }
    }

    // Handles plain "AUTH_OK" as well as JSON {"status":"OK","msg":"Authenticated"} or {"cmd":"AUTH","status":"OK"}
    if (text.contains('AUTH_OK') ||
        (text.contains('"status":"OK"') &&
            text.toLowerCase().contains('authenticat')) ||
        (text.contains('"status": "OK"') &&
            text.toLowerCase().contains('authenticat')) ||
        (text.contains('Authenticated') &&
            (text.contains('"OK"') || text.contains('SUCCESS')))) {
      _authState = AruNusAuthState.authenticated;
      _authStateController.add(_authState);
      if (_pendingAuthCompleter != null &&
          !_pendingAuthCompleter!.isCompleted) {
        _pendingAuthCompleter!.complete('AUTH_OK');
      }
      return;
    } else if (text.contains('AUTH_FAILED') ||
        (text.contains('"status":"FAILED"') &&
            text.toLowerCase().contains('auth')) ||
        (text.contains('"status":"ERROR"') &&
            text.toLowerCase().contains('auth'))) {
      _authState = AruNusAuthState.authFailed;
      _authStateController.add(_authState);
      if (_pendingAuthCompleter != null &&
          !_pendingAuthCompleter!.isCompleted) {
        _pendingAuthCompleter!.complete('AUTH_FAILED');
      }
      return;
    } else if (text.contains('AUTH_REQUIRED')) {
      _authState = AruNusAuthState.authRequired;
      _authStateController.add(_authState);
      if (_pendingAuthCompleter != null &&
          !_pendingAuthCompleter!.isCompleted) {
        _pendingAuthCompleter!.complete('AUTH_REQUIRED');
      }
      return;
    }

    // 1b. Check Change Password responses
    if (text.contains('PASSWORD_CHANGED_OK') ||
        text.contains('PASSWORD_CHANGE_OK') ||
        text.contains('CHANGE_PASSWORD_OK')) {
      if (_pendingChangePasswordCompleter != null &&
          !_pendingChangePasswordCompleter!.isCompleted) {
        _pendingChangePasswordCompleter!.complete('PASSWORD_CHANGE_OK');
      }
      return;
    } else if (text.contains('PASSWORD_CHANGE_FAILED') ||
        text.contains('CHANGE_PASSWORD_FAILED') ||
        text.contains('PASSWORD_MISMATCH')) {
      if (_pendingChangePasswordCompleter != null &&
          !_pendingChangePasswordCompleter!.isCompleted) {
        _pendingChangePasswordCompleter!.complete(text);
      }
      return;
    }

    // 1c. Check Device Info / ID responses
    if (_pendingDeviceIdCompleter != null &&
        !_pendingDeviceIdCompleter!.isCompleted) {
      if (text.startsWith('AVIORA|') ||
          text.startsWith('ARU') ||
          text.contains('device_id') ||
          text.contains('deviceId')) {
        String devId = text;
        if (text.startsWith('{') && text.endsWith('}')) {
          try {
            final decoded = jsonDecode(text) as Map<String, dynamic>;
            devId =
                decoded['device_id']?.toString() ??
                decoded['deviceId']?.toString() ??
                decoded['id']?.toString() ??
                text;
          } catch (_) {}
        } else if (text.contains('|')) {
          final parts = text.split('|');
          if (parts.length >= 2) {
            devId = parts[1].trim(); // AVIORA|ARU001|AAM_ARU|1.0.0 -> ARU001
          }
        }
        _pendingDeviceIdCompleter!.complete(devId);
        return;
      }
    }

    // 1d. Check SET_IDENTITY responses
    if (_pendingSetIdentityCompleter != null &&
        !_pendingSetIdentityCompleter!.isCompleted) {
      if (text.contains('IDENTITY_OK') || text.contains('PROVISION_OK')) {
        _pendingSetIdentityCompleter!.complete(true);
        return;
      } else if (text.contains('IDENTITY_FAILED') ||
          text.contains('PROVISION_FAILED')) {
        _pendingSetIdentityCompleter!.completeError(
          Exception('Firmware failed to set identity: $text'),
        );
        return;
      }
    }

    // 1f. Check SET_CONFIG responses
    if (_pendingSetConfigCompleter != null &&
        !_pendingSetConfigCompleter!.isCompleted &&
        text.startsWith('{') &&
        text.endsWith('}')) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic> &&
            decoded['cmd']?.toString().toUpperCase() == 'SET_CONFIG') {
          final statusStr = decoded['status']?.toString().toUpperCase();
          if (statusStr == 'OK') {
            final cv = (decoded['configVersion'] as num?)?.toInt();
            _pendingSetConfigCompleter!.complete(cv);
          } else {
            _pendingSetConfigCompleter!.completeError(
              StateError(
                decoded['error']?.toString() ??
                    decoded['message']?.toString() ??
                    'SET_CONFIG failed on ARU',
              ),
            );
          }
          return;
        }
      } catch (_) {}
    }

    // 1e. Check SET_BASE_RESP responses (or STATUS JSON confirming baseId)
    if (_pendingSetBaseCompleter != null &&
        !_pendingSetBaseCompleter!.isCompleted) {
      if (text.contains('SET_BASE_RESP') &&
          (text.contains('"status":"OK"') || text.contains('"status": "OK"'))) {
        _pendingSetBaseCompleter!.complete(true);
        return;
      } else if (text.contains('SET_BASE_RESP') &&
          (text.contains('ERR') || text.contains('FAIL'))) {
        _pendingSetBaseCompleter!.completeError(
          Exception('Firmware failed to set base station: $text'),
        );
        return;
      } else if (text.contains('"cmd":"STATUS"') ||
          text.contains('"cmd": "STATUS"')) {
        _pendingSetBaseCompleter!.complete(true);
        return;
      }
    }

    // 2. Check SD_STATUS responses (JSON or text tokens)
    if (_pendingSdStatusCompleter != null &&
        !_pendingSdStatusCompleter!.isCompleted) {
      if (text.startsWith('{') && text.endsWith('}')) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is Map<String, dynamic>) {
            if (decoded.containsKey('total') ||
                decoded.containsKey('total_bytes') ||
                decoded.containsKey('free') ||
                decoded.containsKey('used') ||
                decoded.containsKey('status')) {
              _pendingSdStatusCompleter!.complete(SdCardInfo.fromJson(decoded));
              return;
            }
          }
        } catch (_) {}
      }

      final upper = text.toUpperCase();
      if (upper.contains('SD_STATUS') ||
          upper.contains('SDCARD') ||
          upper.contains('TOTAL_BYTES')) {
        final fields = <String, dynamic>{};
        for (final part in text.split(RegExp(r'[;,|]'))) {
          final separator = part.indexOf('=');
          if (separator <= 0) continue;
          final key = part
              .substring(0, separator)
              .replaceAll(RegExp(r'[^A-Za-z0-9_]'), '')
              .toLowerCase();
          final value = part.substring(separator + 1).trim();
          if (key.isEmpty) continue;
          fields[key] = num.tryParse(value) ?? value;
        }
        if (fields.isNotEmpty) {
          _pendingSdStatusCompleter!.complete(SdCardInfo.fromJson(fields));
          return;
        }
      }
    }

    // Status/configuration responses must be handled independently of SD
    // requests. NUS devices return the same GET response for reconnect,
    // configuration refresh, and telemetry updates.
    if (_pendingStatusCompleter != null &&
        !_pendingStatusCompleter!.isCompleted) {
      if (text.contains('id=') ||
          text.contains('batteryPercent=') ||
          text.contains('sdFreePercent=')) {
        _pendingStatusCompleter!.complete(AruBleStatus.parse(text));
        return;
      }
      if (text.startsWith('{') && text.endsWith('}')) {
        try {
          final decoded = jsonDecode(text);
          if (decoded is Map<String, dynamic> &&
              (decoded['cmd']?.toString().toUpperCase() == 'STATUS' ||
                  decoded.containsKey('id') ||
                  decoded.containsKey('batteryPercent') ||
                  decoded.containsKey('sdFreePercent') ||
                  decoded.containsKey('recordSec') ||
                  decoded.containsKey('configVersion') ||
                  decoded.containsKey('baseId') ||
                  decoded.containsKey('base_id'))) {
            _pendingStatusCompleter!.complete(AruBleStatus.fromJson(decoded));
            return;
          }
        } catch (_) {}
      }
    }

    // 3. Check File Listing protocol
    if (text.contains('FILE_LIST_START')) {
      _currentFileListAccumulator = [];
      return;
    }

    if (text.contains('FILE_LIST_END')) {
      if (_pendingFileListCompleter != null &&
          !_pendingFileListCompleter!.isCompleted) {
        _pendingFileListCompleter!.complete(_currentFileListAccumulator ?? []);
      }
      _currentFileListAccumulator = null;
      return;
    }

    if (text.contains('FILE_ENTRY') || _currentFileListAccumulator != null) {
      // Handle lines like "FILE_ENTRY:owl_call.wav,1048576,0" or {"name":"...","size":...}
      String cleanEntry = text;
      if (cleanEntry.startsWith('FILE_ENTRY:')) {
        cleanEntry = cleanEntry.substring(11).trim();
      } else if (cleanEntry.startsWith('FILE_ENTRY')) {
        cleanEntry = cleanEntry.substring(10).trim();
      }

      if (cleanEntry.isNotEmpty) {
        try {
          if (cleanEntry.startsWith('{') && cleanEntry.endsWith('}')) {
            final map = jsonDecode(cleanEntry) as Map<String, dynamic>;
            final entry = AruFileEntry.fromJson(
              map,
              currentDirectory: _currentListingDir,
            );
            _currentFileListAccumulator?.add(entry);
          } else {
            final entry = AruFileEntry.fromRawEntry(
              cleanEntry,
              currentDirectory: _currentListingDir,
            );
            _currentFileListAccumulator?.add(entry);
          }
        } catch (e) {
          debugPrint('Error parsing file entry: $e');
        }
      }
      return;
    }

    // 4. Check File Download Start / End
    if (text.contains('FILE_START')) {
      // Format: FILE_START:1048576 or JSON {"cmd":"FILE_START","size":1048576}
      int size = 0;
      if (text.startsWith('{') && text.endsWith('}')) {
        try {
          final map = jsonDecode(text) as Map<String, dynamic>;
          size =
              (map['size'] as num?)?.toInt() ??
              (map['size_bytes'] as num?)?.toInt() ??
              0;
        } catch (_) {}
      } else {
        final parts = text.split(':');
        if (parts.length > 1) {
          size = int.tryParse(parts.last.trim()) ?? 0;
        }
      }

      _downloadTotalSize = size;
      _downloadReceivedBytes = 0;
      debugPrint('FILE_START recognized! Expecting size: $size bytes');
      return;
    }

    if (text.contains('FILE_END')) {
      debugPrint('FILE_END recognized! Finishing file write.');
      _finalizeDownload();
      return;
    }

    if (text.contains('DOWNLOAD_FAILED') || text.contains('FILE_NOT_FOUND')) {
      _cleanupDownloadHandles(deleteTemp: true);
      if (_downloadCompleter != null && !_downloadCompleter!.isCompleted) {
        _downloadCompleter!.completeError(
          Exception('File download failed: $text'),
        );
      }
      _isDownloading = false;
      _downloadProgressController.add(
        AruFileDownloadProgress(
          filePath: _downloadingFilePath ?? '',
          totalBytes: _downloadTotalSize,
          receivedBytes: _downloadReceivedBytes,
          progressFraction: 0,
          isCompleted: false,
          errorMessage: text,
        ),
      );
      return;
    }
  }

  void _cleanupDownloadHandles({bool deleteTemp = false}) {
    try {
      _downloadRaf?.closeSync();
    } catch (_) {}
    _downloadRaf = null;
    if (deleteTemp) {
      try {
        if (_downloadTempFile != null && _downloadTempFile!.existsSync()) {
          _downloadTempFile!.deleteSync();
        }
      } catch (_) {}
    }
  }

  Future<void> _finalizeDownload() async {
    if (_downloadTempFile == null ||
        _downloadTargetFile == null ||
        _downloadCompleter == null ||
        _downloadCompleter!.isCompleted) {
      _cleanupDownloadHandles(deleteTemp: true);
      _isDownloading = false;
      return;
    }

    try {
      _cleanupDownloadHandles(deleteTemp: false);
      if (await _downloadTargetFile!.exists()) {
        await _downloadTargetFile!.delete();
      }
      final saveFile = await _downloadTempFile!.rename(
        _downloadTargetFile!.path,
      );

      _downloadProgressController.add(
        AruFileDownloadProgress(
          filePath: _downloadingFilePath ?? '',
          totalBytes: _downloadTotalSize,
          receivedBytes: _downloadTotalSize,
          progressFraction: 1.0,
          isCompleted: true,
          localSavedPath: saveFile.path,
        ),
      );

      _downloadCompleter!.complete(saveFile);
    } catch (e) {
      _cleanupDownloadHandles(deleteTemp: true);
      _downloadCompleter!.completeError(e);
    } finally {
      _isDownloading = false;
      _downloadTempFile = null;
      _downloadTargetFile = null;
      _downloadingFilePath = null;
    }
  }

  /// Serialize all commands so multiple BLE operations do not clash
  Future<T> _runSerialized<T>(Future<T> Function() action) {
    final nextFuture = _lockChain.then((_) => action());
    _lockChain = nextFuture.then((_) {}, onError: (_) {});
    return nextFuture;
  }

  /// Sends a raw JSON string to RX characteristic
  Future<void> sendJson(Map<String, dynamic> payload) async {
    final jsonStr = jsonEncode(payload);
    final bytes = utf8.encode(jsonStr);
    final sanitized = Map<String, dynamic>.from(payload);
    for (final key in sanitized.keys.toList()) {
      final normalizedKey = key.toLowerCase();
      if (normalizedKey.contains('password') ||
          normalizedKey.contains('authorization') ||
          normalizedKey.contains('credential')) {
        sanitized[key] = '***';
      }
    }
    debugPrint('NUS TX Command: ${jsonEncode(sanitized)}');
    const maxChunkSize = 180;
    if (bytes.length <= maxChunkSize) {
      await _rxChar
          .write(bytes, withoutResponse: false)
          .timeout(
            const Duration(seconds: 5),
            onTimeout: () =>
                throw TimeoutException('BLE JSON write timed out.'),
          );
    } else {
      for (int offset = 0; offset < bytes.length; offset += maxChunkSize) {
        final end = (offset + maxChunkSize < bytes.length)
            ? offset + maxChunkSize
            : bytes.length;
        final chunk = bytes.sublist(offset, end);
        await _rxChar
            .write(chunk, withoutResponse: false)
            .timeout(
              const Duration(seconds: 5),
              onTimeout: () =>
                  throw TimeoutException('BLE chunked write timed out'),
            );
      }
    }
  }

  /// Sends a raw legacy command through the NUS RX characteristic.
  /// The firmware accepts both JSON and `SET|...` commands on this endpoint.
  Future<void> sendRawCommand(String command) async {
    final bytes = utf8.encode(command);
    debugPrint('NUS TX Raw Command: $command');
    await _rxChar
        .write(bytes, withoutResponse: false)
        .timeout(
          const Duration(seconds: 8),
          onTimeout: () =>
              throw TimeoutException('Command write timeout: $command'),
        );
  }

  /// 1. Authenticate with device password: {"cmd":"AUTH","password":"..."}
  Future<AruNusAuthState> authenticate(
    String password, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    return _runSerialized(() async {
      _authState = AruNusAuthState.authenticating;
      _authStateController.add(_authState);
      _pendingAuthCompleter = Completer<String>();

      await sendJson({'cmd': 'AUTH', 'password': password});

      try {
        final resp = await _pendingAuthCompleter!.future.timeout(
          timeout,
          onTimeout: () => 'AUTH_FAILED',
        );

        if (resp == 'AUTH_OK') {
          _authState = AruNusAuthState.authenticated;
        } else if (resp == 'AUTH_REQUIRED') {
          _authState = AruNusAuthState.authRequired;
        } else {
          _authState = AruNusAuthState.authFailed;
        }
        _authStateController.add(_authState);
        return _authState;
      } finally {
        _pendingAuthCompleter = null;
      }
    });
  }

  /// 1b. Change ARU BLE Security Password:
  /// Sends {"cmd":"CHANGE_PASSWORD","current":"...","new":"..."}
  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    return _runSerialized(() async {
      _pendingChangePasswordCompleter = Completer<String>();

      await sendJson({
        'cmd': 'CHANGE_PASSWORD',
        'current': currentPassword,
        'new': newPassword,
      });

      try {
        final resp = await _pendingChangePasswordCompleter!.future.timeout(
          timeout,
          onTimeout: () => 'TIMEOUT',
        );

        if (resp.contains('OK')) {
          return true;
        } else {
          throw Exception(resp);
        }
      } finally {
        _pendingChangePasswordCompleter = null;
      }
    });
  }

  /// 1c. Read the physical hardware UID using GET_ID.
  /// Sends {"cmd":"GET_ID"} or "GET"
  Future<String> getPermanentDeviceId({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    return _runSerialized(() async {
      _pendingDeviceIdCompleter = Completer<String>();

      await sendJson({'cmd': 'GET_ID'});

      try {
        final devId = await _pendingDeviceIdCompleter!.future.timeout(timeout);
        if (devId.trim().isEmpty) {
          throw StateError('ARU returned an empty factory hardware UID.');
        }
        return devId.trim();
      } finally {
        _pendingDeviceIdCompleter = null;
      }
    });
  }

  /// 1d. Set Provisioned Identity on ARU via NUS
  Future<bool> setIdentity({
    required String requestId,
    required String hardwareUid,
    required String organizationId,
    required String aruId,
    required String displayName,
    String? baseId,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (organizationId.trim().isEmpty ||
        aruId.trim().isEmpty ||
        displayName.trim().isEmpty) {
      throw ArgumentError(
        'Organization ID, assigned ARU ID, and display name are required.',
      );
    }

    return _runSerialized(() async {
      _pendingSetIdentityCompleter = Completer<bool>();
      _pendingIdentityRequestId = requestId;

      final payload = <String, dynamic>{
        'cmd': 'SET_IDENTITY',
        'requestId': requestId,
        'hardwareUid': hardwareUid,
        'organizationId': organizationId,
        'orgId': organizationId,
        'aruId': aruId,
        'displayName': displayName,
        if (baseId != null && baseId.isNotEmpty) 'baseId': baseId,
      };

      await sendJson(payload);

      try {
        return await _pendingSetIdentityCompleter!.future.timeout(timeout);
      } finally {
        _pendingSetIdentityCompleter = null;
        _pendingIdentityRequestId = null;
      }
    });
  }

  /// Assigns the Firebase-reserved LoRa network and Base Station to this ARU.
  Future<Map<String, dynamic>> setAssignment({
    required String requestId,
    required String networkId,
    required int aruAddress,
    required String baseUid,
    required String baseId,
    required int baseAddress,
    int? syncWord,
    String? organizationId,
    String? aruId,
    String? provisioningAuthorization,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (_authState != AruNusAuthState.authenticated) {
      throw StateError('Authenticate over BLE before assigning LoRa settings.');
    }
    if (aruAddress < 256 || aruAddress > 32767) {
      throw ArgumentError.value(aruAddress, 'aruAddress', 'Must be 256–32767.');
    }
    if (baseAddress < 1 || baseAddress > 255) {
      throw ArgumentError.value(baseAddress, 'baseAddress', 'Must be 1–255.');
    }
    if (requestId.isEmpty ||
        networkId.isEmpty ||
        baseUid.isEmpty ||
        baseId.isEmpty) {
      throw ArgumentError('LoRa assignment identity values cannot be empty.');
    }
    if (provisioningAuthorization != null &&
        (organizationId == null ||
            organizationId.isEmpty ||
            aruId == null ||
            aruId.isEmpty ||
            syncWord == null ||
            syncWord < 0 ||
            syncWord > 255)) {
      throw ArgumentError(
        'Provisioning authorization requires organization, ARU, and valid sync word.',
      );
    }

    return _runSerialized(() async {
      final completer = Completer<Map<String, dynamic>>();
      _pendingSetAssignmentCompleter = completer;
      _pendingAssignmentRequestId = requestId;
      try {
        await sendJson({
          'cmd': 'SET_ASSIGNMENT',
          'requestId': requestId,
          'networkId': networkId,
          'aruAddress': aruAddress,
          'loraAddress': aruAddress,
          'baseUid': baseUid,
          'baseId': baseId,
          'baseAddress': baseAddress,
          'organizationId': ?organizationId,
          'orgId': ?organizationId,
          'aruId': ?aruId,
          'syncWord': ?syncWord,
          'provisioningAuthorization': ?provisioningAuthorization,
        });
        return await completer.future.timeout(timeout);
      } finally {
        _pendingSetAssignmentCompleter = null;
        _pendingAssignmentRequestId = null;
      }
    });
  }

  /// Reads the ARU's saved LoRa assignment after SET_ASSIGNMENT.
  Future<Map<String, dynamic>> getInfo({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (_authState != AruNusAuthState.authenticated) {
      throw StateError('Authenticate over BLE before reading ARU info.');
    }
    return _runSerialized(() async {
      final completer = Completer<Map<String, dynamic>>();
      _pendingGetInfoCompleter = completer;
      try {
        await sendJson({'cmd': 'GET_INFO'});
        return await completer.future.timeout(timeout);
      } finally {
        _pendingGetInfoCompleter = null;
      }
    });
  }

  /// Clears the ARU's registration identity after a matching firmware response.
  Future<Map<String, dynamic>> resetIdentity({
    required String requestId,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (_authState != AruNusAuthState.authenticated) {
      throw StateError(
        'Authenticate over BLE before resetting the ARU identity.',
      );
    }
    if (requestId.isEmpty) {
      throw ArgumentError.value(requestId, 'requestId', 'Must not be empty.');
    }

    return _runSerialized(() async {
      final completer = Completer<Map<String, dynamic>>();
      _pendingResetIdentityCompleter = completer;
      _pendingResetIdentityRequestId = requestId;
      try {
        await sendJson({
          'cmd': 'RESET_IDENTITY',
          'requestId': requestId,
          'confirmReset': true,
        });
        final response = await completer.future.timeout(timeout);
        if (response['status']?.toString().toUpperCase() != 'RESET') {
          throw StateError(
            response['error']?.toString() ??
                'ARU rejected identity reset '
                    '(${response['status'] ?? 'unknown status'}).',
          );
        }
        return response;
      } finally {
        _pendingResetIdentityCompleter = null;
        _pendingResetIdentityRequestId = null;
      }
    });
  }

  /// 1e. Assign the ARU to a Base Station.
  Future<bool> setBaseStation(
    String baseId, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (_authState != AruNusAuthState.authenticated) {
      throw StateError(
        'Authenticate over BLE before setting the Base Station.',
      );
    }
    final normalizedBaseId = baseId.trim();
    return _runSerialized(() async {
      _pendingSetBaseCompleter = Completer<bool>();
      await sendJson({'cmd': 'SET_BASE', 'baseId': normalizedBaseId});
      try {
        return await _pendingSetBaseCompleter!.future.timeout(timeout);
      } finally {
        _pendingSetBaseCompleter = null;
      }
    });
  }

  /// Persists the researcher-visible ARU name without changing its ARU ID.
  Future<void> setName(String name) async {
    if (_authState != AruNusAuthState.authenticated) {
      throw StateError('Authenticate over BLE before setting the ARU name.');
    }
    final normalizedName = name.trim();
    if (normalizedName.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Cannot be empty.');
    }
    await _runSerialized(
      () => sendJson({'cmd': 'SET_NAME', 'name': normalizedName}),
    );
  }

  /// 1f. Batch Configuration: {"cmd":"SET_CONFIG","config":{...}}
  Future<int?> setConfig(
    Map<String, dynamic> config, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    return _runSerialized(() async {
      final payload = <String, dynamic>{'cmd': 'SET_CONFIG', 'config': config};
      final encoded = jsonEncode(payload);
      if (encoded.length >= 500) {
        throw ArgumentError(
          'SET_CONFIG payload (${encoded.length} bytes) exceeds 500-byte limit.',
        );
      }
      _pendingSetConfigCompleter = Completer<int?>();
      await sendJson(payload);
      try {
        return await _pendingSetConfigCompleter!.future.timeout(timeout);
      } finally {
        _pendingSetConfigCompleter = null;
      }
    });
  }

  /// 2. Request SD Card status: {"cmd":"SD_STATUS"}
  Future<SdCardInfo> getSdStatus({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    return _runSerialized(() async {
      _pendingSdStatusCompleter = Completer<SdCardInfo>();

      await sendJson({'cmd': 'SD_STATUS'});

      try {
        final info = await _pendingSdStatusCompleter!.future.timeout(
          timeout,
          onTimeout: () {
            // Return fallback empty or not mounted if no JSON arrived
            return const SdCardInfo(
              totalBytes: 0,
              usedBytes: 0,
              recordingCount: 0,
              state: SdCardState.unknown,
              isAvailable: false,
            );
          },
        );
        return info;
      } finally {
        _pendingSdStatusCompleter = null;
      }
    });
  }

  /// Request the current ARU telemetry and configuration snapshot.
  Future<AruBleStatus> getStatus({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    return _runSerialized(() async {
      _pendingStatusCompleter = Completer<AruBleStatus>();
      await sendJson({'cmd': 'GET'});

      try {
        return await _pendingStatusCompleter!.future.timeout(timeout);
      } finally {
        _pendingStatusCompleter = null;
      }
    });
  }

  /// 3. Request File List: {"cmd":"LIST_FILES","path":"/..."}
  Future<List<AruFileEntry>> listFiles({
    String path = '/',
    Duration timeout = const Duration(seconds: 15),
  }) async {
    return _runSerialized(() async {
      _currentListingDir = path;
      _pendingFileListCompleter = Completer<List<AruFileEntry>>();
      _currentFileListAccumulator = [];

      await sendJson({'cmd': 'LIST_FILES', 'path': path});

      try {
        final list = await _pendingFileListCompleter!.future.timeout(
          timeout,
          onTimeout: () => _currentFileListAccumulator ?? [],
        );
        return list;
      } finally {
        _pendingFileListCompleter = null;
        _currentFileListAccumulator = null;
      }
    });
  }

  /// 4. Download File: {"cmd":"DOWNLOAD_FILE","path":"/..."}
  Future<File> downloadFile(
    String path, {
    Duration timeout = const Duration(minutes: 5),
  }) async {
    return _runSerialized(() async {
      final appDir = await getApplicationDocumentsDirectory();
      final recordingsDir = Directory('${appDir.path}/recordings');
      if (!await recordingsDir.exists()) {
        await recordingsDir.create(recursive: true);
      }
      final fileName = path.split('/').last;
      final safeName = fileName.isEmpty ? 'downloaded_recording.wav' : fileName;
      _downloadTargetFile = File('${recordingsDir.path}/$safeName');
      _downloadTempFile = File('${recordingsDir.path}/$safeName.part');
      _downloadRaf = _downloadTempFile!.openSync(mode: FileMode.write);

      _isDownloading = true;
      _downloadingFilePath = path;
      _downloadTotalSize = 0;
      _downloadReceivedBytes = 0;
      _downloadCompleter = Completer<File>();

      await sendJson({'cmd': 'DOWNLOAD_FILE', 'path': path});

      try {
        return await _downloadCompleter!.future.timeout(
          timeout,
          onTimeout: () {
            _cleanupDownloadHandles(deleteTemp: true);
            _isDownloading = false;
            throw TimeoutException('File transfer timed out for $path');
          },
        );
      } finally {
        _cleanupDownloadHandles(deleteTemp: false);
        _isDownloading = false;
        _downloadCompleter = null;
      }
    });
  }

  void dispose() {
    _cleanupDownloadHandles(deleteTemp: true);
    _txSubscription?.cancel();
    _authStateController.close();
    _downloadProgressController.close();
    _statusController.close();
  }
}
