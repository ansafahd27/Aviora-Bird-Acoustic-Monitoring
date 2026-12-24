import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:bird_monitoring_app/models/aru_configuration.dart';
import 'package:bird_monitoring_app/models/recording_config.dart';

void main() {
  test('serializes one complete remote configuration payload', () {
    final configuration = AruConfiguration.defaults();
    final payload =
        jsonDecode(configuration.toPayload()) as Map<String, dynamic>;

    expect(payload['recording'], isA<Map<String, dynamic>>());
    expect(payload['playback'], isA<Map<String, dynamic>>());
    expect(payload['dutyWindows'], hasLength(3));
  });

  test('rejects values outside firmware-supported ranges', () {
    final invalid = AruConfiguration.defaults().copyWith(
      recordingDurationSeconds: 10,
      playbackVolume: 101,
    );

    expect(ConfigurationValidator.validate(invalid), hasLength(1));
  });

  test('supports requested sample rates and manual one-hour recordings', () {
    expect(RecordingConfig.supportedSampleRates, [16000, 32000, 44100, 48000]);
    final config = AruConfiguration.defaults().copyWith(
      recordingDurationSeconds: 3600,
      sampleRateHz: 16000,
    );

    expect(ConfigurationValidator.validate(config), isEmpty);
  });

  test('accepts explicit filter cutoffs below Nyquist', () {
    final config = AruConfiguration.defaults().copyWith(
      sampleRateHz: 16000,
      filterEnabled: true,
      highPassHz: 300,
      lowPassHz: 4000,
    );

    expect(ConfigurationValidator.validate(config), isEmpty);
  });

  test('does not default filter cutoff values when filtering is enabled', () {
    final config = AruConfiguration.defaults().copyWith(filterEnabled: true);

    expect(config.highPassHz, 0);
    expect(config.lowPassHz, 0);
    expect(ConfigurationValidator.validate(config), isNotEmpty);
  });
}
