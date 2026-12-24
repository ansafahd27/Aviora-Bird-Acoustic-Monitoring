import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../models/aru_file_entry.dart';
import '../models/aru_recording.dart';
import '../models/sd_card_info.dart';
import '../services/ble/aru_ble_nus_client.dart';
import '../services/storage/aru_sd_card_service.dart';
import '../services/storage/local_audio_storage_service.dart';

class RecordingsProvider extends ChangeNotifier {
  RecordingsProvider({
    AruSdCardService? sdCardService,
    LocalAudioStorageService? localService,
  })  : _sdCardService = sdCardService ?? AruSdCardService(),
        _localService = localService ?? LocalAudioStorageService();

  final AruSdCardService _sdCardService;
  final LocalAudioStorageService _localService;

  List<AruRecording> _recordings = [];
  List<AruRecording> _sdRecordings = [];
  List<AruFileEntry> _currentDirectoryFiles = [];
  String _currentDirectoryPath = '/';
  SdCardInfo? _sdCardInfo;
  bool _isLoading = false;
  String? _filterAruId;
  String _searchQuery = '';
  final Map<String, double> _downloadProgress = {};

  List<AruRecording> get recordings => _recordings;
  List<AruRecording> get sdRecordings => _sdRecordings;
  List<AruFileEntry> get currentDirectoryFiles => _currentDirectoryFiles;
  String get currentDirectoryPath => _currentDirectoryPath;
  SdCardInfo? get sdCardInfo => _sdCardInfo;
  bool get isLoading => _isLoading;
  String? get filterAruId => _filterAruId;
  String get searchQuery => _searchQuery;
  Map<String, double> get downloadProgress => _downloadProgress;

  List<AruRecording> get filteredRecordings {
    return _recordings.where((r) {
      if (_filterAruId != null && _filterAruId!.isNotEmpty && r.aruId != _filterAruId) {
        return false;
      }
      if (_searchQuery.isNotEmpty &&
          !r.fileName.toLowerCase().contains(_searchQuery.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Attach the active BLE NUS client so SD operations use real hardware
  void attachNusClient(AruBleNusClient? client) {
    _sdCardService.attachNusClient(client);
  }

  Future<void> loadRecordings() async {
    _isLoading = true;
    notifyListeners();

    try {
      final localList = await _localService.getDownloadedRecordings();
      _recordings = [...localList]..sort(AruRecording.newestFirst);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadSdCardRecordings(String aruId) async {
    _isLoading = true;
    notifyListeners();

    try {
      _sdCardInfo = await _sdCardService.getSdCardInfo(aruId);
      _sdRecordings = await _sdCardService.listRecordings(aruId);
      await loadDirectory(aruId: aruId, path: _currentDirectoryPath);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> refreshSdStatus(String aruId) async {
    try {
      _sdCardInfo = await _sdCardService.getSdCardInfo(aruId);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> loadDirectory({required String aruId, String path = '/'}) async {
    _isLoading = true;
    _currentDirectoryPath = path;
    notifyListeners();

    try {
      final files = await _sdCardService.listFiles(aruId: aruId, path: path);
      _currentDirectoryFiles = files;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void navigateUpDirectory(String aruId) {
    if (_currentDirectoryPath == '/' || _currentDirectoryPath.isEmpty) return;
    final parts = _currentDirectoryPath.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isNotEmpty) {
      parts.removeLast();
    }
    final parent = parts.isEmpty ? '/' : '/${parts.join('/')}';
    loadDirectory(aruId: aruId, path: parent);
  }

  void setFilterAruId(String? aruId) {
    _filterAruId = aruId;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  Future<void> downloadRecording(AruRecording recording) async {
    _downloadProgress[recording.id] = 0.01;
    notifyListeners();

    try {
      await for (final progress in _sdCardService.downloadRecordingStream(recording)) {
        _downloadProgress[recording.id] = progress;
        notifyListeners();
      }
    } finally {
      _downloadProgress.remove(recording.id);
      await loadRecordings();
      notifyListeners();
    }
  }

  Future<File?> downloadFileEntry({required String aruId, required AruFileEntry fileEntry}) async {
    _downloadProgress[fileEntry.path] = 0.01;
    notifyListeners();

    try {
      final file = await _sdCardService.downloadFile(remotePath: fileEntry.path);
      await loadRecordings();
      return file;
    } finally {
      _downloadProgress.remove(fileEntry.path);
      notifyListeners();
    }
  }

  Future<void> shareRecording(AruRecording recording) async {
    if (recording.localPath != null) {
      await _localService.shareRecording(recording.localPath!);
    }
  }

  Future<void> deleteRecording(AruRecording recording) async {
    if (recording.localPath != null) {
      await _localService.deleteRecording(recording.localPath!);
      _recordings.removeWhere((r) => r.id == recording.id);
      notifyListeners();
    } else {
      _recordings.removeWhere((r) => r.id == recording.id);
      notifyListeners();
    }
  }
}
