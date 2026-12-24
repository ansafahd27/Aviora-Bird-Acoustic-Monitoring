import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/config/app_config.dart';
import '../../models/member_model.dart';

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

/// Authenticated REST client for organization, member, and device provisioning.
class ApiService {
  ApiService({http.Client? client, String? baseUrl, this.firebaseAuth})
    : _client = client ?? http.Client(),
      _baseUrl = (baseUrl ?? AppConfig.apiBaseUrl).replaceFirst(
        RegExp(r'/$'),
        '',
      );

  final http.Client _client;
  final String _baseUrl;
  final FirebaseAuth? firebaseAuth;

  Future<Map<String, dynamic>> loginOrganization({
    required String email,
    required String password,
  }) => _request(
    'POST',
    '/auth/login',
    body: {'email': email.trim().toLowerCase(), 'password': password},
    authenticated: false,
  );

  Future<Map<String, dynamic>> loginMember({
    required String organizationId,
    required String email,
    required String password,
  }) => _request(
    'POST',
    '/auth/member/login',
    body: {
      'orgId': organizationId.trim(),
      'email': email.trim().toLowerCase(),
      'password': password,
    },
    authenticated: false,
  );

  Future<List<MemberModel>> fetchMembers(String organizationId) async {
    final response = await _request(
      'GET',
      '/organizations/${_segment(organizationId)}/members',
    );
    final data = response['data'];
    final raw =
        response['members'] ??
        (data is Map ? data['members'] ?? data : data) ??
        response;
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map(
            (value) => MemberModel.fromJson(_stringMap(value), organizationId),
          )
          .toList();
    }
    if (raw is Map) {
      return raw.entries
          .where((entry) => entry.value is Map)
          .map(
            (entry) => MemberModel.fromJson(
              _stringMap(entry.value as Map)
                ..putIfAbsent('memberId', () => entry.key.toString()),
              organizationId,
            ),
          )
          .toList();
    }
    throw const FormatException(
      'The members endpoint returned an invalid response.',
    );
  }

  Future<void> createMember({
    required String organizationId,
    required String username,
    required String displayName,
    required String role,
  }) async {
    await _request(
      'POST',
      '/organizations/${_segment(organizationId)}/members',
      body: {
        'username': username.trim(),
        'displayName': displayName.trim(),
        'role': role,
      },
    );
  }

  Future<void> updateMember({
    required String organizationId,
    required String memberId,
    required String username,
    required String displayName,
  }) async {
    await _request(
      'PATCH',
      '/organizations/${_segment(organizationId)}/members/${_segment(memberId)}',
      body: {'username': username.trim(), 'displayName': displayName.trim()},
    );
  }

  Future<void> assignMemberRole({
    required String organizationId,
    required String memberId,
    required String role,
  }) async {
    await _request(
      'PATCH',
      '/organizations/${_segment(organizationId)}/members/${_segment(memberId)}/role',
      body: {'role': role},
    );
  }

  Future<void> setMemberStatus({
    required String organizationId,
    required String memberId,
    required bool active,
  }) async {
    await _request(
      'PATCH',
      '/organizations/${_segment(organizationId)}/members/${_segment(memberId)}/status',
      body: {'active': active},
    );
  }

  Future<void> inviteMemberPasswordReset({
    required String organizationId,
    required String memberId,
  }) async {
    await _request(
      'POST',
      '/organizations/${_segment(organizationId)}/members/${_segment(memberId)}/password-reset-invitations',
    );
  }

  Future<Map<String, dynamic>> reserveBase({
    required String organizationId,
    String? baseId,
    String? deviceUid,
  }) => _request(
    'POST',
    '/organizations/${_segment(organizationId)}/bases/reserve',
    body: {
      if (baseId != null && baseId.trim().isNotEmpty) 'baseId': baseId.trim(),
      if (deviceUid != null && deviceUid.trim().isNotEmpty)
        'deviceUid': deviceUid.trim(),
    },
  );

  Future<Map<String, dynamic>> fetchBaseProvisioning({
    required String organizationId,
    required String baseId,
    required String reservationId,
  }) => _request(
    'POST',
    '/organizations/${_segment(organizationId)}/bases/${_segment(baseId)}/provisioning',
    body: {'reservationId': reservationId},
  );

  Future<void> confirmBaseProvisioning({
    required String organizationId,
    required String baseId,
    required String reservationId,
    required String deviceUid,
  }) async {
    await _request(
      'POST',
      '/organizations/${_segment(organizationId)}/bases/${_segment(baseId)}/confirm',
      body: {'reservationId': reservationId, 'deviceUid': deviceUid},
    );
  }

  Future<void> failBaseProvisioning({
    required String organizationId,
    required String baseId,
    required String reservationId,
  }) async {
    await _request(
      'POST',
      '/organizations/${_segment(organizationId)}/bases/${_segment(baseId)}/provisioning/failed',
      body: {'reservationId': reservationId, 'retryable': true},
    );
  }

  Future<Map<String, dynamic>> reserveAru({
    required String organizationId,
    required String baseId,
    required String deviceUid,
  }) => _request(
    'POST',
    '/organizations/${_segment(organizationId)}/arus/reserve',
    body: {'baseId': baseId, 'deviceUid': deviceUid},
  );

  Future<void> bindAruReservation({
    required String organizationId,
    required String aruId,
    required String reservationId,
    required String deviceUid,
  }) async {
    await _request(
      'POST',
      '/organizations/${_segment(organizationId)}/arus/${_segment(aruId)}/provisioning/bind',
      body: {'reservationId': reservationId, 'deviceUid': deviceUid},
    );
  }

  Future<void> confirmAruProvisioning({
    required String organizationId,
    required String aruId,
    required String reservationId,
    required String deviceUid,
  }) async {
    await _request(
      'POST',
      '/organizations/${_segment(organizationId)}/arus/${_segment(aruId)}/provisioning',
      body: {'reservationId': reservationId, 'deviceUid': deviceUid},
    );
  }

  Future<void> failAruProvisioning({
    required String organizationId,
    required String aruId,
    required String reservationId,
  }) async {
    await _request(
      'POST',
      '/organizations/${_segment(organizationId)}/arus/${_segment(aruId)}/provisioning/failed',
      body: {'reservationId': reservationId, 'retryable': true},
    );
  }

  Future<void> changePassword({
    required String organizationId,
    required String accountId,
    required String accountType,
    required String currentPassword,
    required String newPassword,
  }) async {
    await _request(
      'POST',
      '/organizations/${_segment(organizationId)}/$accountType/${_segment(accountId)}/password',
      body: {'currentPassword': currentPassword, 'newPassword': newPassword},
    );
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'ngrok-skip-browser-warning': 'true',
    };
    if (authenticated) {
      final user = (firebaseAuth ?? FirebaseAuth.instance).currentUser;
      if (user == null) {
        throw StateError('Sign in before calling the Aviora API.');
      }
      final token = await user.getIdToken();
      if (token == null || token.isEmpty) {
        throw StateError('Firebase did not provide an ID token.');
      }
      headers['Authorization'] = 'Bearer $token';
    }

    final uri = Uri.parse('$_baseUrl$path');
    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);

    final response = await http.Response.fromStream(
      await _client.send(request).timeout(const Duration(seconds: 20)),
    );
    final text = utf8.decode(response.bodyBytes);
    Map<String, dynamic> payload = {};
    if (text.trim().isNotEmpty) {
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        payload = _stringMap(decoded);
      } else {
        throw const FormatException('The Aviora API returned invalid JSON.');
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message =
          payload['message']?.toString() ??
          payload['error']?.toString() ??
          'API request failed (${response.statusCode}).';
      throw ApiException(response.statusCode, message);
    }
    if (payload['data'] is Map) {
      return _stringMap(payload['data'] as Map);
    }
    return payload;
  }

  String _segment(String value) => Uri.encodeComponent(value.trim());

  static Map<String, dynamic> _stringMap(Map<dynamic, dynamic> value) =>
      value.map((key, entry) => MapEntry(key.toString(), entry));

  @visibleForTesting
  void close() => _client.close();
}
