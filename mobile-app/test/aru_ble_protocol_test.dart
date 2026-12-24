import 'dart:async';
import 'dart:convert';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bird_monitoring_app/models/aru_ble_status.dart';
import 'package:bird_monitoring_app/models/aru_file_entry.dart';
import 'package:bird_monitoring_app/models/sd_card_info.dart';
import 'package:bird_monitoring_app/services/ble/ble_constants.dart';
import 'package:bird_monitoring_app/services/ble/aru_ble_nus_client.dart';

void main() {
  group('ARU BLE Protocol & Parsing Tests', () {
    test(
      'setBaseStation accepts the firmware SET_BASE acknowledgement',
      () async {
        final tx = _FakeCharacteristic();
        final client = AruBleNusClient(
          device: _FakeDevice(),
          rxChar: tx,
          txChar: tx,
        );
        addTearDown(() {
          client.dispose();
          tx.close();
        });

        expect(
          await client.authenticate('test-password'),
          AruNusAuthState.authenticated,
        );
        expect(
          await client.setBaseStation(
            'BASE_4C79F1',
            timeout: const Duration(milliseconds: 100),
          ),
          isTrue,
        );
      },
    );

    test('AruBleStatus parses semicolon-separated status string correctly', () {
      const raw =
          'id=ARU001;fw=1.0.0;configVersion=4;batteryVoltage=3.80;batteryPercent=52;sdFreePercent=94;rtc=1794144000;latitude=6.927079;longitude=79.861244;gpsActive=1;recordSec=10;playEnabled=1;playSec=10;playRep=2;playVol=80';

      final status = AruBleStatus.parse(raw);

      expect(status.id, 'ARU001');
      expect(status.firmwareVersion, '1.0.0');
      expect(status.configVersion, 4);
      expect(status.batteryVoltage, 3.80);
      expect(status.batteryPercent, 52);
      expect(status.sdFreePercent, 94);
      expect(status.rtcSeconds, 1794144000);
      expect(status.latitude, 6.927079);
      expect(status.longitude, 79.861244);
      expect(status.gpsActive, isTrue);
      expect(status.recordSec, 10);
      expect(status.playEnabled, isTrue);
      expect(status.playSec, 10);
      expect(status.playRep, 2);
      expect(status.playVol, 80);
      expect(status.rtcDateTime, isNotNull);
    });

    test('BleConstants provides correct v1.2.0 NUS UUIDs and device name', () {
      expect(
        BleConstants.nusServiceUuid,
        '6E400001-B5A3-F393-E0A9-E50E24DCCA9E',
      );
      expect(
        BleConstants.nusRxCharacteristicUuid,
        '6E400002-B5A3-F393-E0A9-E50E24DCCA9E',
      );
      expect(
        BleConstants.nusTxCharacteristicUuid,
        '6E400003-B5A3-F393-E0A9-E50E24DCCA9E',
      );
      expect(BleConstants.nusDeviceName, 'Aviora-ARU');
      expect(BleConstants.preferredMtu, 512);

      expect(
        BleConstants.aruServiceUuid,
        '8f6d0001-7c5a-4d2e-9b31-6a76696f7261',
      );
      expect(
        BleConstants.deviceInfoCharacteristicUuid,
        '8f6d0002-7c5a-4d2e-9b31-6a76696f7261',
      );
      expect(
        BleConstants.commandCharacteristicUuid,
        '8f6d0003-7c5a-4d2e-9b31-6a76696f7261',
      );
      expect(
        BleConstants.statusCharacteristicUuid,
        '8f6d0004-7c5a-4d2e-9b31-6a76696f7261',
      );

      expect(BleConstants.cmdGet, 'GET');
      expect(BleConstants.cmdFetchGps, 'FETCH_GPS');
      expect(BleConstants.cmdTime(1794144000), 'TIME|1794144000');
      expect(BleConstants.cmdRecordSec(10), 'SET|RECORD_SEC|10');
      expect(BleConstants.cmdSampleRate(32000), 'SET|SAMPLE_RATE|32000');
      expect(BleConstants.cmdPlayEnabled(true), 'SET|PLAY_ENABLED|1');
      expect(BleConstants.cmdPlaySec(10), 'SET|PLAY_SEC|10');
      expect(BleConstants.cmdPlayRep(2), 'SET|PLAY_REP|2');
      expect(BleConstants.cmdPlayVol(80), 'SET|PLAY_VOL|80');
      expect(
        BleConstants.cmdDutyWindow('D1', true, 17, 0, 22, 0),
        'SET|D1|1|17|0|22|0',
      );
      expect(
        BleConstants.cmdDutyWindow('D2', true, 3, 0, 5, 0),
        'SET|D2|1|3|0|5|0',
      );
      expect(
        BleConstants.cmdDutyWindow('D3', true, 8, 0, 11, 0),
        'SET|D3|1|8|0|11|0',
      );
    });

    test('AruBleStatus parses firmware JSON field names', () {
      final status = AruBleStatus.fromJson({
        'cmd': 'STATUS',
        'id': 'ESP32S3-7016AB9E139C',
        'hardwareUid': 'ESP32S3-7016AB9E139C',
        'baseId': 'BASE_001',
        'state': 'UNPROVISIONED',
        'batteryPercent': 100,
        'sdFreePercent': 0,
        'rtcTime': 1794490906,
        'latitude': 6.927079,
        'longitude': 79.861244,
        'gpsActive': true,
        'recordingEnabled': true,
        'recordingState': false,
        'recordingDurationSeconds': 60,
        'sampleRateHz': 32000,
        'playbackEnabled': false,
        'playbackDurationSeconds': 15,
        'playbackRepetitions': 3,
        'playbackVolume': 80,
        'playbackState': true,
        'playbackFile': '/owl_call.wav',
      });

      expect(status.id, 'ESP32S3-7016AB9E139C');
      expect(status.hardwareUid, 'ESP32S3-7016AB9E139C');
      expect(status.baseId, 'BASE_001');
      expect(status.deviceState, 'UNPROVISIONED');
      expect(status.rtcSeconds, 1794490906);
      expect(status.latitude, 6.927079);
      expect(status.longitude, 79.861244);
      expect(status.gpsActive, isTrue);
      expect(status.recordingEnabled, isTrue);
      expect(status.recordingState, isFalse);
      expect(status.recordSec, 60);
      expect(status.sampleRateHz, 32000);
      expect(status.playEnabled, isFalse);
      expect(status.playSec, 15);
      expect(status.playRep, 3);
      expect(status.playVol, 80);
      expect(status.playbackState, isTrue);
      expect(status.playbackFile, '/owl_call.wav');
    });

    test('AruBleStatus parses the deployed ARU STATUS payload', () {
      final status = AruBleStatus.parse(
        '{"id":"KLN_ARU_01","state":"HEARTBEAT","rtcTime":2313941504,'
        '"configVersion":10,"recordingState":false,"recordSec":10,'
        '"recordingDurationSec":10,"sampleRateHz":22050,"playSec":10,'
        '"playbackDurationSec":10,"playRep":2,"playbackRepetitions":2,'
        '"playVol":50,"playbackVolume":50,"playEnabled":true,'
        '"playbackEnabled":true,"playbackFile":"/owl_call.wav"}',
      );

      expect(status.id, 'KLN_ARU_01');
      expect(status.rtcSeconds, 2313941504);
      expect(status.configVersion, 10);
      expect(status.recordingState, isFalse);
      expect(status.recordSec, 10);
      expect(status.sampleRateHz, 22050);
      expect(status.playEnabled, isTrue);
      expect(status.playSec, 10);
      expect(status.playRep, 2);
      expect(status.playVol, 50);
      expect(status.playbackFile, '/owl_call.wav');
    });

    test('AruBleStatus parses compact firmware STATUS keys', () {
      final status = AruBleStatus.fromJson({
        'cmd': 'STATUS',
        'id': 'ARU_9915A3',
        'bid': 'BASE_4C79F1',
        'uid': 'ESP32S3-7016AB9E139C',
        'la': 256,
        'st': 'HB',
        'bp': 70,
        'bv': 3.936,
        'sd': 98,
        'sdm': true,
        'lt': 6.927079,
        'ln': 79.861244,
        'ga': false,
        'rtc': 1796558673,
        'cv': 45,
        'err': 0,
        'rs': false,
        'ps': false,
        'rSec': 30,
        'sr': 16000,
        'pSec': 20,
        'pRep': 2,
        'pVol': 85,
        'pEn': true,
        'pFile': '/call/owl_call.wav',
        'fEn': true,
        'hp': 250,
        'lp': 4000,
        'gn': 1,
        'D1': [1, 15, 0, 22, 0],
        'D2': [0, 3, 0, 5, 0],
        'D3': [1, 8, 0, 11, 0],
      });

      expect(status.id, 'ARU_9915A3');
      expect(status.baseId, 'BASE_4C79F1');
      expect(status.hardwareUid, 'ESP32S3-7016AB9E139C');
      expect(status.loraAddress, 256);
      expect(status.deviceState, 'HB');
      expect(status.batteryPercent, 70);
      expect(status.batteryVoltage, 3.936);
      expect(status.sdFreePercent, 98);
      expect(status.sdCardMounted, isTrue);
      expect(status.latitude, 6.927079);
      expect(status.longitude, 79.861244);
      expect(status.gpsActive, isFalse);
      expect(status.rtcSeconds, 1796558673);
      expect(status.configVersion, 45);
      expect(status.hardwareErrors, 0);
      expect(status.recordingState, isFalse);
      expect(status.playbackState, isFalse);
      expect(status.recordSec, 30);
      expect(status.sampleRateHz, 16000);
      expect(status.playSec, 20);
      expect(status.playRep, 2);
      expect(status.playVol, 85);
      expect(status.playEnabled, isTrue);
      expect(status.playbackFile, '/call/owl_call.wav');
      expect(status.filterEnabled, isTrue);
      expect(status.filterHighPassHz, 250);
      expect(status.filterLowPassHz, 4000);
      expect(status.filterGain, 1);
      expect(status.dutyWindows['D1']?.enabled, isTrue);
      expect(status.dutyWindows['D1']?.formatTimeRange(), '15:00 - 22:00');
      expect(status.dutyWindows['D2']?.enabled, isFalse);
      expect(status.dutyWindows['D2']?.formatTimeRange(), '03:00 - 05:00');
      expect(status.dutyWindows['D3']?.enabled, isTrue);
      expect(status.dutyWindows['D3']?.formatTimeRange(), '08:00 - 11:00');
    });

    test('SdCardInfo parses JSON responses from ESP32 SD_STATUS', () {
      final jsonMap = {
        'total_bytes': 31914983424,
        'used_bytes': 2147483648,
        'file_count': 42,
        'status': 'OK',
      };

      final sd = SdCardInfo.fromJson(jsonMap);
      expect(sd.totalBytes, 31914983424);
      expect(sd.usedBytes, 2147483648);
      expect(sd.freeBytes, 29767499776);
      expect(sd.isAvailable, isTrue);
      expect(sd.recordingCount, 42);
      expect(sd.usedPercent, 7);
    });

    test('AruFileEntry parses files and directories and identifies types', () {
      final wavEntry = AruFileEntry.fromRawEntry(
        'owl_call.wav,1048576,0',
        currentDirectory: '/Recordings',
      );
      expect(wavEntry.name, 'owl_call.wav');
      expect(wavEntry.path, '/Recordings/owl_call.wav');
      expect(wavEntry.isDirectory, isFalse);
      expect(wavEntry.sizeBytes, 1048576);
      expect(wavEntry.isAudio, isTrue);
      expect(wavEntry.isText, isFalse);

      final dirEntry = AruFileEntry.fromRawEntry(
        'DIR|Recordings',
        currentDirectory: '/',
      );
      expect(dirEntry.name, 'Recordings');
      expect(dirEntry.path, '/Recordings');
      expect(dirEntry.isDirectory, isTrue);
      expect(dirEntry.fileType, AruFileType.directory);

      final txtEntry = AruFileEntry.fromJson({
        'name': 'config.txt',
        'size': 512,
        'is_dir': false,
      });
      expect(txtEntry.isText, isTrue);
      expect(txtEntry.isAudio, isFalse);
    });
  });
}

class _FakeDevice implements BluetoothDevice {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCharacteristic implements BluetoothCharacteristic {
  final _notifications = StreamController<List<int>>.broadcast();

  @override
  Stream<List<int>> get onValueReceived => _notifications.stream;

  void close() => _notifications.close();

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #write) {
      final command =
          jsonDecode(
                utf8.decode(invocation.positionalArguments.first as List<int>),
              )
              as Map<String, dynamic>;
      final response = switch (command['cmd']) {
        'AUTH' => {'cmd': 'AUTH', 'status': 'OK'},
        'SET_BASE' => {
          'cmd': 'SET_BASE',
          'status': 'OK',
          'baseId': command['baseId'],
        },
        _ => null,
      };
      if (response != null) {
        _notifications.add(utf8.encode(jsonEncode(response)));
      }
      return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}
