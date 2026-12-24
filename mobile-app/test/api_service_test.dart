import 'dart:convert';

import 'package:bird_monitoring_app/services/api/api_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'member login posts orgId, email, and password to its endpoint',
    () async {
      late http.Request capturedRequest;
      final service = ApiService(
        baseUrl: 'https://api.aviora.test/v1',
        client: MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            jsonEncode({
              'data': {'customToken': 'firebase-custom-token'},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final response = await service.loginMember(
        organizationId: 'ORG_001',
        email: 'researcher@example.org',
        password: 'password',
      );

      expect(capturedRequest.method, 'POST');
      expect(capturedRequest.url.path, '/v1/auth/member/login');
      expect(jsonDecode(capturedRequest.body), {
        'orgId': 'ORG_001',
        'email': 'researcher@example.org',
        'password': 'password',
      });
      expect(capturedRequest.headers.containsKey('authorization'), isFalse);
      expect(capturedRequest.headers['ngrok-skip-browser-warning'], 'true');
      expect(
        capturedRequest.headers.entries.any(
          (header) =>
              header.key.toLowerCase() == 'content-type' &&
              header.value == 'application/json',
        ),
        isTrue,
      );
      expect(response['customToken'], 'firebase-custom-token');
      service.close();
    },
  );

  test('organization login posts only email and password', () async {
    late http.Request capturedRequest;
    final service = ApiService(
      baseUrl: 'https://api.aviora.test/v1',
      client: MockClient((request) async {
        capturedRequest = request;
        return http.Response('{}', 200);
      }),
    );

    await service.loginOrganization(
      email: 'admin@example.org',
      password: 'password',
    );

    expect(capturedRequest.url.path, '/v1/auth/login');
    expect(jsonDecode(capturedRequest.body), {
      'email': 'admin@example.org',
      'password': 'password',
    });
    service.close();
  });

  test('reservations and provisioning use protected backend routes', () async {
    final requests = <http.Request>[];
    final service = ApiService(
      baseUrl: 'https://api.aviora.test/v1',
      firebaseAuth: _FakeFirebaseAuth(),
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('{}', 200);
      }),
    );

    await service.reserveBase(organizationId: 'ORG_001');
    await service.fetchBaseProvisioning(
      organizationId: 'ORG_001',
      baseId: 'BASE_001',
      reservationId: 'base-reservation',
    );
    await service.confirmBaseProvisioning(
      organizationId: 'ORG_001',
      baseId: 'BASE_001',
      reservationId: 'base-reservation',
      deviceUid: 'base-device-uid',
    );
    await service.reserveAru(
      organizationId: 'ORG_001',
      baseId: 'BASE_001',
      deviceUid: 'aru-device-uid',
    );
    await service.bindAruReservation(
      organizationId: 'ORG_001',
      aruId: 'ARU_001',
      reservationId: 'aru-reservation',
      deviceUid: 'aru-device-uid',
    );
    await service.confirmAruProvisioning(
      organizationId: 'ORG_001',
      aruId: 'ARU_001',
      reservationId: 'aru-reservation',
      deviceUid: 'aru-device-uid',
    );

    expect(requests.map((request) => request.url.path), [
      '/v1/organizations/ORG_001/bases/reserve',
      '/v1/organizations/ORG_001/bases/BASE_001/provisioning',
      '/v1/organizations/ORG_001/bases/BASE_001/confirm',
      '/v1/organizations/ORG_001/arus/reserve',
      '/v1/organizations/ORG_001/arus/ARU_001/provisioning/bind',
      '/v1/organizations/ORG_001/arus/ARU_001/provisioning',
    ]);
    expect(jsonDecode(requests[1].body), {'reservationId': 'base-reservation'});
    expect(jsonDecode(requests[2].body), {
      'reservationId': 'base-reservation',
      'deviceUid': 'base-device-uid',
    });
    expect(jsonDecode(requests[4].body), {
      'reservationId': 'aru-reservation',
      'deviceUid': 'aru-device-uid',
    });
    expect(
      requests.every(
        (request) => request.headers['authorization'] == 'Bearer test-id-token',
      ),
      isTrue,
    );
    expect(
      requests.every(
        (request) => request.headers['ngrok-skip-browser-warning'] == 'true',
      ),
      isTrue,
    );
    service.close();
  });
}

class _FakeFirebaseAuth implements FirebaseAuth {
  @override
  User? get currentUser => _FakeFirebaseUser();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseUser implements User {
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async =>
      'test-id-token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
