import 'dart:async';
import 'dart:io';

import '../../models/aru_file_entry.dart';
import '../../models/aru_recording.dart';
import '../../models/recording_config.dart';
import '../../models/sd_card_info.dart';
import '../ble/aru_ble_nus_client.dart';

/// Service responsible for browsing ARU SD Card files, querying capacity,
/// navigating folders, and downloading binary recordings using the active
/// BLE NUS connection.
class AruSdCardService {
  AruSdCardService({AruBleNusClient? nusClient})
    : _nusClient = nusClient; // ignore: prefer_initializing_formals

  AruBleNusClient? _nusClient;

  void attachNusClient(AruBleNusClient? client) {
    _nusClient = client;
  }

  bool get isHardwareBleConnected => _nusClient != null;

  /// Query SD card status (total, used, state) from real hardware BLE using {"cmd":"SD_STATUS"}
  Future<SdCardInfo> getSdCardInfo(String aruId) async {
    if (_nusClient != null) {
      try {
        final info = await _nusClient!.getSdStatus();
        return info;
      } catch (e) {
        return const SdCardInfo(
          totalBytes: 0,
          usedBytes: 0,
          recordingCount: 0,
          state: SdCardState.error,
          isAvailable: false,
        );
      }
    }

    // ARU not locally connected via BLE
    return const SdCardInfo(
      totalBytes: 0,
      usedBytes: 0,
      recordingCount: 0,
      state: SdCardState.unknown,
      isAvailable: false,
    );
  }

  /// Query directory entries using {"cmd":"LIST_FILES","path":path}
  Future<List<AruFileEntry>> listFiles({
    required String aruId,
    String path = '/',
  }) async {
    if (_nusClient != null) {
      try {
        return await _nusClient!.listFiles(path: path);
      } catch (e) {
        return [];
      }
    }
    return [];
  }

  /// Query file list from ARU microSD card mapped as AruRecording objects
  Future<List<AruRecording>> listRecordings(String aruId) async {
    if (_nusClient != null) {
      try {
        final entries = await _nusClient!.listFiles(path: '/');
        final recordings = <AruRecording>[];
        for (final entry in entries) {
          if (!entry.isDirectory && entry.isAudio) {
            recordings.add(
              AruRecording(
                fileName: entry.name,
                aruId: aruId,
                recordedAt: DateTime.now(),
                durationSeconds: 60,
                sizeBytes: entry.sizeBytes,
                container: AudioContainer.wav,
                source: RecordingSource.sdCard,
                isDemo: false,
              ),
            );
          }
        }
        return recordings;
      } catch (_) {
        return [];
      }
    }
    return [];
  }

  /// Download a file from ARU over BLE chunked transfer using {"cmd":"DOWNLOAD_FILE","path":path}
  Stream<double> downloadRecordingStream(AruRecording recording) async* {
    if (_nusClient != null) {
      final path = recording.fileName.startsWith('/')
          ? recording.fileName
          : '/${recording.fileName}';
      final completer = Completer<void>();

      StreamSubscription? sub;
      sub = _nusClient!.downloadProgressStream.listen((progress) {
        if (progress.filePath == path ||
            progress.filePath.endsWith(recording.fileName)) {
          if (progress.errorMessage != null && !completer.isCompleted) {
            completer.completeError(Exception(progress.errorMessage));
          } else if (progress.isCompleted && !completer.isCompleted) {
            completer.complete();
          }
        }
      });

      try {
        final downloadFuture = _nusClient!.downloadFile(path);
        downloadFuture.then(
          (_) {
            if (!completer.isCompleted) completer.complete();
          },
          onError: (Object error, StackTrace stack) {
            if (!completer.isCompleted) {
              completer.completeError(error, stack);
            }
          },
        );

        while (!completer.isCompleted) {
          await Future.delayed(const Duration(milliseconds: 100));
        }

        await downloadFuture;
        yield 1.0;
      } finally {
        await sub.cancel();
      }
      return;
    }

    throw StateError('ARU is not connected over BLE.');
  }

  /// Direct file download returning saved local File
  Future<File> downloadFile({required String remotePath}) async {
    if (_nusClient == null) {
      throw StateError('ARU BLE connection not established.');
    }
    return await _nusClient!.downloadFile(remotePath);
  }
}
