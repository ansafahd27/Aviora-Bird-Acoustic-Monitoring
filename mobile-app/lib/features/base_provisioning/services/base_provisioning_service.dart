import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../services/api/api_service.dart';
import '../models/base_config_model.dart';
import 'base_http_service.dart';

enum ProvisioningStage {
  idle,
  connectingAp,
  verifyingBase,
  submittingConfig,
  baseSavingConfig,
  connectingWifi,
  firebaseAuthenticating,
  registeringCloud,
  waitingForInternet,
  provisioned,
  error,
}

/// Orchestrates the multi-stage provisioning flow between local Base AP HTTP
/// calls and backend provisioning confirmation.
class BaseProvisioningService {
  BaseProvisioningService({
    BaseHttpService? httpService,
    ApiService? apiService,
  }) : _httpService = httpService ?? BaseHttpService(),
       _api = apiService ?? ApiService();

  final BaseHttpService _httpService;
  final ApiService _api;
  String? lastError;

  /// Polls the local Base Station HTTP status as long as reachable.
  /// Once AP shuts down and the Base joins Wi-Fi, waits for backend confirmation.
  Stream<ProvisioningStage> startProvisioningFlow({
    required BaseConfigModel config,
    Duration timeout = const Duration(minutes: 3),
  }) async* {
    lastError = null;
    yield ProvisioningStage.submittingConfig;

    try {
      // 1. Submit configuration via HTTP POST /api/provision
      final submitResult = await _httpService.submitProvisioning(config);
      debugPrint(
        'Base provisioning request accepted: ${submitResult['success']}',
      );
    } catch (e) {
      debugPrint('Submit config failed: $e');
      lastError = e.toString();
      yield ProvisioningStage.error;
      return;
    }

    yield ProvisioningStage.baseSavingConfig;
    await Future.delayed(const Duration(seconds: 2));

    // 2. Poll local status until AP shuts down or transitions to WIFI_CONNECTING
    int localPolls = 0;
    bool switchedToCloud = false;

    while (localPolls < 10 && !switchedToCloud) {
      localPolls++;
      try {
        final status = await _httpService.getBaseStatus();
        final stateStr = status.provisioningState.toUpperCase();

        if (stateStr.contains('WIFI_CONNECTING')) {
          yield ProvisioningStage.connectingWifi;
        } else if (stateStr.contains('FIREBASE_AUTHENTICATION')) {
          yield ProvisioningStage.firebaseAuthenticating;
        } else if (stateStr.contains('REGISTER') ||
            stateStr.contains('ENROLL')) {
          yield ProvisioningStage.registeringCloud;
        } else if (stateStr == 'PROVISIONED') {
          yield ProvisioningStage.waitingForInternet;
          return;
        } else if (status.isErrorState) {
          lastError =
              status.errorMessage ??
              'Base reported provisioning state: ${status.provisioningState}';
          yield ProvisioningStage.error;
          return;
        }
      } catch (e) {
        // When Base shuts down its AP to connect to Organization Wi-Fi,
        // local HTTP will fail. This is expected.
        debugPrint('Local HTTP unreachable (Base AP likely switched): $e');
        switchedToCloud = true;
      }
      await Future.delayed(const Duration(seconds: 2));
    }

    // 3. The AP is expected to disappear while the Base joins the configured
    // network. Do not report this normal transition as a provisioning error.
    yield ProvisioningStage.connectingWifi;
    await Future.delayed(const Duration(seconds: 4));

    yield ProvisioningStage.firebaseAuthenticating;
    await Future.delayed(const Duration(seconds: 3));

    yield ProvisioningStage.registeringCloud;
    yield ProvisioningStage.waitingForInternet;
  }

  /// Confirms Base enrollment after the phone has returned to the internet.
  ///
  /// This is deliberately separate from AP submission because the phone
  /// normally loses internet access when it joins the Base setup AP.
  Future<bool> confirmCloudRegistration({
    required BaseConfigModel config,
    Duration timeout = const Duration(minutes: 2),
  }) async {
    final reservationId = config.reservationId;
    if (reservationId == null || reservationId.isEmpty) {
      lastError = 'Base provisioning reservation ID is missing.';
      return false;
    }
    try {
      await _api
          .confirmBaseProvisioning(
            organizationId: config.organizationId,
            baseId: config.baseId,
            reservationId: reservationId,
            deviceUid: config.deviceUid,
          )
          .timeout(timeout);
      return true;
    } catch (e) {
      lastError = e.toString();
      debugPrint('Backend Base confirmation failed: $e');
      return false;
    }
  }
}
