import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/base_config_model.dart';
import '../models/base_info_model.dart';
import '../services/base_http_service.dart';
import '../services/base_provisioning_service.dart';
import '../services/base_wifi_service.dart';

class BaseProvisioningProvider extends ChangeNotifier {
  BaseProvisioningProvider({
    BaseWifiService? wifiService,
    BaseHttpService? httpService,
    BaseProvisioningService? provisioningService,
  }) : wifiService = wifiService ?? BaseWifiService(),
       _httpService = httpService ?? BaseHttpService(),
       _provisioningService = provisioningService ?? BaseProvisioningService();

  final BaseWifiService wifiService;
  final BaseHttpService _httpService;
  final BaseProvisioningService _provisioningService;

  // State
  String? _selectedBaseId;
  String? _apPassword;
  Map<String, dynamic>? _baseReservation;
  BaseInfoModel? _baseInfo;
  ProvisioningStage _currentStage = ProvisioningStage.idle;
  String? _errorMessage;
  bool _isLoading = false;

  StreamSubscription<ProvisioningStage>? _provisioningSub;

  // Getters
  String? get selectedBaseId => _selectedBaseId;
  String? get apPassword => _apPassword;
  Map<String, dynamic>? get baseReservation => _baseReservation;
  BaseInfoModel? get baseInfo => _baseInfo;
  ProvisioningStage get currentStage => _currentStage;
  String? get errorMessage => _errorMessage;
  bool get isLoading => _isLoading;

  void setSelectedBaseId(String id) {
    _selectedBaseId = id.trim().toUpperCase();
    _errorMessage = null;
    notifyListeners();
  }

  void setApPassword(String password) {
    _apPassword = password;
    notifyListeners();
  }

  void setBaseReservation(Map<String, dynamic> reservation) {
    _baseReservation = Map<String, dynamic>.unmodifiable(reservation);
    notifyListeners();
  }

  /// Verifies AP connection by querying the Base Station HTTP `/api/info`.
  Future<bool> verifyBaseConnection() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final info = await _httpService.getBaseInfo();
      final reservedBaseId = _baseReservation?['baseId']?.toString().trim();
      if (reservedBaseId == null || reservedBaseId.isEmpty) {
        throw StateError(
          'The backend Base reservation is missing its assigned Base ID.',
        );
      }
      if (info.deviceUid.isEmpty) {
        throw StateError('The connected Base did not report its hardware UID.');
      }
      if (info.isProvisioned) {
        throw StateError('This Base is already provisioned.');
      }
      _baseInfo = info;
      _selectedBaseId = reservedBaseId.toUpperCase();
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Base connection verification failed: $e');
      _errorMessage = e is StateError
          ? e.message.toString()
          : 'Could not reach Base Station at 192.168.4.1. Please make sure your phone is connected to the Base AP Wi-Fi.';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Submits Base configuration and monitors the complete transition through
  /// Base AP shutdown, Wi-Fi connection, device authentication, and enrollment.
  void submitConfiguration(BaseConfigModel config) {
    _provisioningSub?.cancel();
    _currentStage = ProvisioningStage.submittingConfig;
    _errorMessage = null;
    notifyListeners();

    _provisioningSub = _provisioningService
        .startProvisioningFlow(config: config)
        .listen(
          (stage) {
            _currentStage = stage;
            if (stage == ProvisioningStage.error) {
              _errorMessage =
                  _provisioningService.lastError ??
                  'Provisioning failed. Please verify the Base response and try again.';
            }
            notifyListeners();
          },
          onError: (err) {
            _currentStage = ProvisioningStage.error;
            _errorMessage = 'Provisioning error: $err';
            notifyListeners();
          },
        );
  }

  Future<void> retryCloudRegistration(BaseConfigModel config) async {
    _provisioningSub?.cancel();
    _currentStage = ProvisioningStage.registeringCloud;
    _errorMessage = null;
    notifyListeners();

    final confirmed = await _provisioningService.confirmCloudRegistration(
      config: config,
    );
    if (confirmed) {
      _currentStage = ProvisioningStage.provisioned;
    } else {
      _currentStage = ProvisioningStage.waitingForInternet;
      _errorMessage =
          _provisioningService.lastError ??
          'Reconnect the phone to internet Wi-Fi or mobile data, then retry backend verification.';
    }
    notifyListeners();
  }

  void reset() {
    _provisioningSub?.cancel();
    _selectedBaseId = null;
    _apPassword = null;
    _baseReservation = null;
    _baseInfo = null;
    _currentStage = ProvisioningStage.idle;
    _errorMessage = null;
    _isLoading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _provisioningSub?.cancel();
    super.dispose();
  }
}
