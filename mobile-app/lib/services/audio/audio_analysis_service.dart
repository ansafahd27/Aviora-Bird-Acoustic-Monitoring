import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

class AudioAnalysisResult {
  const AudioAnalysisResult({
    required this.sampleRate,
    required this.duration,
    required this.spectrogram,
    required this.detectedWindows,
    required this.minFrequencyHz,
    required this.maxFrequencyHz,
  });

  final int sampleRate;
  final Duration duration;
  final List<List<double>> spectrogram;
  final List<Duration> detectedWindows;
  final int minFrequencyHz;
  final int maxFrequencyHz;

  bool get hasPotentialBirdCalls => detectedWindows.isNotEmpty;
}

class AudioAnalysisService {
  const AudioAnalysisService();

  /// Runs parsing and FFT work away from Flutter's UI isolate.
  Future<AudioAnalysisResult> analyze(File file) async {
    final raw = await compute(_analyzeWavPath, file.path);
    return AudioAnalysisResult(
      sampleRate: raw['sampleRate'] as int,
      duration: Duration(milliseconds: raw['durationMilliseconds'] as int),
      spectrogram: (raw['spectrogram'] as List)
          .map((row) => List<double>.from(row as List))
          .toList(),
      detectedWindows: (raw['detectedMilliseconds'] as List)
          .cast<int>()
          .map((milliseconds) => Duration(milliseconds: milliseconds))
          .toList(),
      minFrequencyHz: raw['minFrequencyHz'] as int,
      maxFrequencyHz: raw['maxFrequencyHz'] as int,
    );
  }
}

Map<String, dynamic> _analyzeWavPath(String path) {
  final bytes = File(path).readAsBytesSync();
  if (bytes.length < 44 ||
      String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
      String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
    throw const FormatException('Only PCM WAV files are supported.');
  }

  final view = ByteData.sublistView(bytes);
  var offset = 12;
  var sampleRate = 0;
  var channels = 1;
  var bitsPerSample = 16;
  var dataStart = -1;
  var dataLength = 0;

  while (offset + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
    final length = view.getUint32(offset + 4, Endian.little);
    final chunkEnd = math.min(bytes.length, offset + 8 + length).toInt();
    if (id == 'fmt ' && offset + 24 <= bytes.length) {
      channels = view.getUint16(offset + 10, Endian.little);
      sampleRate = view.getUint32(offset + 12, Endian.little);
      bitsPerSample = view.getUint16(offset + 22, Endian.little);
    } else if (id == 'data') {
      dataStart = offset + 8;
      dataLength = chunkEnd - dataStart;
      break;
    }
    offset = chunkEnd + (length.isOdd ? 1 : 0);
  }

  if (sampleRate <= 0 ||
      channels <= 0 ||
      dataStart < 0 ||
      bitsPerSample != 16) {
    throw const FormatException('The WAV must contain 16-bit PCM audio.');
  }

  final frameBytes = channels * 2;
  final sampleCount = dataLength ~/ frameBytes;
  if (sampleCount < 512) {
    throw const FormatException('The audio is too short to analyze.');
  }

  const minFrequencyHz = 400;
  const maxFrequencyHz = 4000;
  // Keep memory bounded for long field recordings while retaining the whole
  // recording timeline for detection timestamps.
  const maxSamples = 1000000;
  final maxBandStride = math.max(1, sampleRate ~/ (maxFrequencyHz * 2));
  final sampleStride = math.min(
    math.max(1, sampleCount ~/ maxSamples),
    maxBandStride,
  );
  final effectiveRate = math.max(1, sampleRate ~/ sampleStride);
  final samples = <double>[];
  for (var index = 0; index < sampleCount; index += sampleStride) {
    var total = 0.0;
    for (var channel = 0; channel < channels; channel++) {
      final position = dataStart + index * frameBytes + channel * 2;
      total += view.getInt16(position, Endian.little) / 32768.0;
    }
    samples.add(total / channels);
  }

  const windowSize = 512;
  final maxWindows = 720;
  final naturalHop = (samples.length - windowSize) ~/ maxWindows;
  final hopSize = math.max(256, naturalHop);
  final window = List<double>.generate(
    windowSize,
    (index) => 0.5 - 0.5 * math.cos(2 * math.pi * index / (windowSize - 1)),
  );
  final rows = <List<double>>[];
  final detected = <int>[];

  for (var start = 0; start + windowSize <= samples.length; start += hopSize) {
    final magnitudes = _fftMagnitudes(
      samples,
      start: start,
      window: window,
      size: windowSize,
    );
    final bandMagnitudes = <double>[];
    var bandEnergy = 0.0;
    for (var bin = 0; bin < magnitudes.length; bin++) {
      final frequency = bin * effectiveRate / windowSize;
      if (frequency >= minFrequencyHz && frequency <= maxFrequencyHz) {
        final magnitude = magnitudes[bin];
        bandMagnitudes.add(magnitude);
        bandEnergy += magnitude;
      }
    }

    if (bandMagnitudes.isEmpty) continue;
    final bandPeak = bandMagnitudes.reduce(math.max);
    rows.add(
      bandMagnitudes.map((value) => value / (bandPeak + 0.000001)).toList(),
    );
    final bandAverage = bandEnergy / bandMagnitudes.length;
    if (bandAverage > 0.45 && bandPeak > 1.5) {
      detected.add((start * sampleStride * 1000) ~/ sampleRate);
    }
  }

  return {
    'sampleRate': sampleRate,
    'durationMilliseconds': (sampleCount * 1000) ~/ sampleRate,
    'spectrogram': rows,
    'detectedMilliseconds': _mergeDetectedWindows(detected),
    'minFrequencyHz': minFrequencyHz,
    'maxFrequencyHz': maxFrequencyHz,
  };
}

List<int> _mergeDetectedWindows(List<int> timestamps) {
  if (timestamps.isEmpty) return const [];
  final merged = <int>[timestamps.first];
  for (final timestamp in timestamps.skip(1)) {
    if (timestamp - merged.last >= 1500) {
      merged.add(timestamp);
    }
  }
  return merged;
}

List<double> _fftMagnitudes(
  List<double> samples, {
  required int start,
  required List<double> window,
  required int size,
}) {
  final real = List<double>.filled(size, 0);
  final imaginary = List<double>.filled(size, 0);
  for (var index = 0; index < size; index++) {
    real[index] = samples[start + index] * window[index];
  }

  var j = 0;
  for (var i = 1; i < size; i++) {
    var bit = size >> 1;
    while ((j & bit) != 0) {
      j ^= bit;
      bit >>= 1;
    }
    j ^= bit;
    if (i < j) {
      final realValue = real[i];
      real[i] = real[j];
      real[j] = realValue;
    }
  }

  for (var length = 2; length <= size; length <<= 1) {
    final angle = -2 * math.pi / length;
    final half = length >> 1;
    for (var startIndex = 0; startIndex < size; startIndex += length) {
      for (var index = 0; index < half; index++) {
        final phase = angle * index;
        final cosine = math.cos(phase);
        final sine = math.sin(phase);
        final even = startIndex + index;
        final odd = even + half;
        final rotatedReal = real[odd] * cosine - imaginary[odd] * sine;
        final rotatedImaginary = real[odd] * sine + imaginary[odd] * cosine;
        real[odd] = real[even] - rotatedReal;
        imaginary[odd] = imaginary[even] - rotatedImaginary;
        real[even] += rotatedReal;
        imaginary[even] += rotatedImaginary;
      }
    }
  }

  return List<double>.generate(
    size ~/ 2,
    (index) => math.sqrt(
      real[index] * real[index] + imaginary[index] * imaginary[index],
    ),
  );
}
