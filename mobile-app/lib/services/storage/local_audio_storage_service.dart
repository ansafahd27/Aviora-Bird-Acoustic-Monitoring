import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/aru_recording.dart';

/// Manages local audio files stored on the phone, file sharing, export, and deletion.
class LocalAudioStorageService {
  LocalAudioStorageService();

  Future<Directory> getAudioStorageDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final audioDir = Directory('${appDir.path}/recordings');
    if (!await audioDir.exists()) {
      await audioDir.create(recursive: true);
    }
    return audioDir;
  }

  /// List recordings stored locally on mobile
  Future<List<AruRecording>> getDownloadedRecordings() async {
    final dir = await getAudioStorageDirectory();
    final files = dir.listSync().whereType<File>().toList();

    return files.map((file) {
      final name = file.uri.pathSegments.last;
      final stat = file.statSync();
      return AruRecording(
        fileName: name,
        aruId: name.split('_').first,
        recordedAt: stat.modified,
        durationSeconds: 60,
        sizeBytes: stat.size,
        uploadStatus: UploadStatus.uploaded,
        source: RecordingSource.cloud,
        localPath: file.path,
        isDemo: false,
      );
    }).toList();
  }

  /// Share a downloaded audio file
  Future<void> shareRecording(String filePath) async {
    final xfile = XFile(filePath);
    await SharePlus.instance.share(
      ShareParams(
        files: [xfile],
        subject: 'ARU Audio Recording',
      ),
    );
  }

  /// Delete a local audio recording
  Future<bool> deleteRecording(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
        return true;
      }
    } catch (e) {
      debugPrint('Error deleting recording: $e');
    }
    return false;
  }
}
