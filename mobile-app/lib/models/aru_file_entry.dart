/// Types of files found on the ARU SD card.
enum AruFileType {
  audio,
  text,
  directory,
  other,
}

/// Represents an item in the ARU SD card file browser.
class AruFileEntry {
  const AruFileEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.sizeBytes = 0,
  });

  final String name;
  final String path;
  final bool isDirectory;
  final int sizeBytes;

  AruFileType get fileType {
    if (isDirectory) return AruFileType.directory;
    final lower = name.toLowerCase();
    if (lower.endsWith('.wav') || lower.endsWith('.mp3') || lower.endsWith('.aac') || lower.endsWith('.flac')) {
      return AruFileType.audio;
    }
    if (lower.endsWith('.txt') || lower.endsWith('.log') || lower.endsWith('.csv') || lower.endsWith('.json') || lower.endsWith('.ini')) {
      return AruFileType.text;
    }
    return AruFileType.other;
  }

  bool get isAudio => fileType == AruFileType.audio;
  bool get isText => fileType == AruFileType.text;

  factory AruFileEntry.fromJson(Map<String, dynamic> json, {String currentDirectory = '/'}) {
    final name = json['name'] as String? ?? json['filename'] as String? ?? '';
    final isDir = json['is_dir'] as bool? ?? json['isDirectory'] as bool? ?? (json['type'] == 'dir');
    final size = json['size'] as num? ?? json['size_bytes'] as num? ?? 0;

    String cleanDir = currentDirectory;
    if (!cleanDir.endsWith('/')) cleanDir = '$cleanDir/';
    final fullPath = json['path'] as String? ?? (cleanDir + name);

    return AruFileEntry(
      name: name,
      path: fullPath,
      isDirectory: isDir,
      sizeBytes: size.toInt(),
    );
  }

  /// Parses from standard raw line format if firmware sends plain string format,
  /// e.g. "DIR|Recordings" or "FILE|owl_call.wav|1048576" or "name,size,is_dir"
  factory AruFileEntry.fromRawEntry(dynamic data, {String currentDirectory = '/'}) {
    if (data is Map<String, dynamic>) {
      return AruFileEntry.fromJson(data, currentDirectory: currentDirectory);
    }
    final str = data.toString().trim();
    String cleanDir = currentDirectory;
    if (!cleanDir.endsWith('/')) cleanDir = '$cleanDir/';

    if (str.startsWith('{') && str.endsWith('}')) {
      // JSON format
      return AruFileEntry.fromJson({}, currentDirectory: currentDirectory);
    }

    if (str.contains('|')) {
      final parts = str.split('|');
      final isDir = parts[0].toUpperCase() == 'DIR';
      final name = parts.length > 1 ? parts[1] : '';
      final size = parts.length > 2 ? int.tryParse(parts[2]) ?? 0 : 0;
      return AruFileEntry(
        name: name,
        path: cleanDir + name,
        isDirectory: isDir,
        sizeBytes: size,
      );
    } else if (str.contains(',')) {
      final parts = str.split(',');
      final name = parts[0].trim();
      final size = parts.length > 1 ? int.tryParse(parts[1].trim()) ?? 0 : 0;
      final isDir = parts.length > 2 ? (parts[2].trim() == '1' || parts[2].trim().toLowerCase() == 'true' || parts[2].trim().toLowerCase() == 'dir') : false;
      return AruFileEntry(
        name: name,
        path: cleanDir + name,
        isDirectory: isDir,
        sizeBytes: size,
      );
    }

    return AruFileEntry(
      name: str,
      path: cleanDir + str,
      isDirectory: false,
      sizeBytes: 0,
    );
  }
}
