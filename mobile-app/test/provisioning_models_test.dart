import 'package:bird_monitoring_app/features/base_provisioning/models/base_config_model.dart';
import 'package:bird_monitoring_app/features/base_provisioning/models/base_info_model.dart';
import 'package:bird_monitoring_app/models/member_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Base payload carries the backend-authorized network configuration', () {
    const config = BaseConfigModel(
      baseId: 'BASE001',
      organizationId: 'ORG_001',
      backendUrl: 'https://api.aviora.test',
      baseName: 'North Base',
      wifiSSID: 'research-wifi',
      wifiPassword: 'wifi-secret',
      provisioningAuthorization: 'one-time-auth',
      deviceUid: 'firebase-uid',
      deviceCredential: 'device-credential',
      networkId: '100001',
      syncWord: 49,
      radioSettings: {
        'frequency': 433000000,
        'syncWord': 49,
        'bandwidth': 125000,
        'spreadingFactor': 7,
        'codingRate': 5,
        'configVersion': 1,
      },
      loraAddress: 10,
      reservationId: 'reservation-1',
    );

    final payload = config.toJson();

    expect(payload['orgId'], 'ORG_001');
    expect(payload['baseId'], 'BASE001');
    expect(payload['baseId'], isNot(payload['deviceUid']));
    expect(payload['backendUrl'], 'https://api.aviora.test');
    expect(payload['deviceUid'], 'firebase-uid');
    expect(payload['deviceCredential'], 'device-credential');
    expect(payload['networkId'], '100001');
    expect(payload['syncWord'], 49);
    expect(payload['wifiSSID'], 'research-wifi');
    expect(payload['wifiPassword'], 'wifi-secret');
    expect(payload['provisioningAuthorization'], 'one-time-auth');
    expect(payload['networkConfig'], config.radioSettings);

    final restored = BaseConfigModel.fromJson(payload);
    expect(restored.networkId, config.networkId);
    expect(restored.syncWord, config.syncWord);
    expect(restored.radioSettings, config.radioSettings);
    expect(restored.reservationId, config.reservationId);
  });

  test(
    'Base AP identifier is exposed as hardware UID, not assigned Base ID',
    () {
      final info = BaseInfoModel.fromJson({
        'baseId': 'BASE_2C470968',
        'deviceUid': 'BASE_2C470968',
        'provisioned': false,
      });

      expect(info.deviceUid, 'BASE_2C470968');
      expect(info.isProvisioned, isFalse);
    },
  );

  test('Base AP can report hardware UID without an assigned baseId key', () {
    final info = BaseInfoModel.fromJson({
      'deviceUid': 'BASE_2C470968',
      'provisioned': false,
    });

    expect(info.baseId, 'BASE_2C470968');
    expect(info.deviceUid, 'BASE_2C470968');
  });

  test('member model maps backend username, role, and active state', () {
    final member = MemberModel.fromJson({
      'memberId': 'member-1',
      'username': 'researcher01',
      'displayName': 'Researcher One',
      'role': 'researcher',
      'active': true,
    }, 'ORG_001');

    expect(member.memberId, 'member-1');
    expect(member.organizationId, 'ORG_001');
    expect(member.name, 'Researcher One');
    expect(member.username, 'researcher01');
    expect(member.role, 'researcher');
    expect(member.isActive, isTrue);
  });
}
