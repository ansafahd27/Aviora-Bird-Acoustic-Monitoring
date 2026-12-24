import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../models/base_config_model.dart';
import '../models/base_info_model.dart';

/// HTTP Client communicating with the ESP32 Base Station over its local AP.
///
/// Default Base Gateway: `http://192.168.4.1`
/// Endpoints:
/// - GET  `/api/info`
/// - GET  `/api/status`
/// - POST `/api/provision`
/// - POST `/api/reset`
class BaseHttpService {
  BaseHttpService({this.gatewayIp = '192.168.4.1'});

  final String gatewayIp;

  String get _baseUrl => 'http://$gatewayIp';

  HttpClient _createClient() {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 5);
    return client;
  }

  /// GET `/api/info`
  /// Retrieves Base identity, firmware version, and initial provisioning state.
  Future<BaseInfoModel> getBaseInfo() async {
    final client = _createClient();
    try {
      final uri = Uri.parse('$_baseUrl/api/info');
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 5));
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );

      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Failed to get Base info: HTTP status ${response.statusCode}',
        );
      }

      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid JSON response format from Base');
      }

      return BaseInfoModel.fromJson(decoded);
    } finally {
      client.close();
    }
  }

  /// GET `/api/status`
  /// Retrieves current provisioning and connection progression.
  Future<BaseInfoModel> getBaseStatus() async {
    final client = _createClient();
    try {
      final uri = Uri.parse('$_baseUrl/api/status');
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 4));
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );

      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Failed to get Base status: HTTP status ${response.statusCode}',
        );
      }

      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid JSON status from Base');
      }

      return BaseInfoModel.fromJson(decoded);
    } finally {
      client.close();
    }
  }

  /// POST `/api/provision`
  /// Submits the Wi-Fi credentials and organization configuration to the Base.
  Future<Map<String, dynamic>> submitProvisioning(
    BaseConfigModel config,
  ) async {
    final client = _createClient();
    try {
      final uri = Uri.parse('$_baseUrl/api/provision');
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 6));
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');

      final payload = config.toJsonString();
      final payloadBytes = utf8.encode(payload);
      // Some ESP32 HTTP handlers do not parse chunked request bodies. Send a
      // fixed-length UTF-8 body so the firmware receives only JSON bytes.
      request.contentLength = payloadBytes.length;
      request.add(payloadBytes);

      final response = await request.close().timeout(
        const Duration(seconds: 6),
      );
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode != HttpStatus.ok &&
          response.statusCode != HttpStatus.created &&
          response.statusCode != HttpStatus.accepted &&
          response.statusCode != HttpStatus.noContent) {
        throw HttpException(
          'Provisioning submission failed (${response.statusCode}).',
        );
      }

      if (body.trim().isEmpty) {
        return {'success': true};
      }

      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      return {'success': true, 'message': body};
    } finally {
      client.close();
    }
  }

  /// POST `/api/reset`
  /// Requests an authorized reset/re-provisioning when supported.
  Future<Map<String, dynamic>> resetBase() async {
    final client = _createClient();
    try {
      final uri = Uri.parse('$_baseUrl/api/reset');
      final request = await client
          .postUrl(uri)
          .timeout(const Duration(seconds: 5));
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Reset request failed: HTTP ${response.statusCode}',
        );
      }

      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      return {'success': true};
    } finally {
      client.close();
    }
  }
}
