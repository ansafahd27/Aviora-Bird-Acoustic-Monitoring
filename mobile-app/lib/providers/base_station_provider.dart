import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/base_station.dart';
import '../services/base_station_repository.dart';

class BaseStationProvider extends ChangeNotifier {
  BaseStationProvider({BaseStationRepository? repository})
    : _repository = repository ?? BaseStationRepository() {
    _freshnessTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_baseStations.any((station) => station.requireFreshness)) {
        notifyListeners();
      }
    });
  }

  final BaseStationRepository _repository;

  List<BaseStation> _baseStations = [];
  bool _isLoading = false;
  String? _errorMessage;
  String? _currentOrgId;
  StreamSubscription<List<BaseStation>>? _subscription;
  Timer? _freshnessTimer;

  List<BaseStation> get baseStations => _baseStations;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// Sets the active organization ID and listens to its real-time base station stream.
  void setOrganization(String orgId) {
    if (_currentOrgId == orgId) return;
    _currentOrgId = orgId;

    _subscription?.cancel();
    _subscription = _repository
        .streamBaseStations(orgId)
        .listen(
          (stations) {
            _baseStations = stations;
            _isLoading = false;
            notifyListeners();
          },
          onError: (e) {
            _errorMessage = e.toString();
            _isLoading = false;
            notifyListeners();
          },
        );

    loadBaseStations();
  }

  Future<void> loadBaseStations() async {
    if (_currentOrgId == null || _currentOrgId!.isEmpty) {
      _baseStations = [];
      notifyListeners();
      return;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _baseStations = await _repository.fetchBaseStations(_currentOrgId!);
    } catch (e) {
      _errorMessage = 'Failed to load Base Stations: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  BaseStation? getById(String id) {
    try {
      return _baseStations.firstWhere((bs) => bs.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Register a new base station.
  Future<void> registerBaseStation({
    required String baseId,
    required String displayName,
    String? location,
    double? latitude,
    double? longitude,
  }) async {
    if (_currentOrgId == null || _currentOrgId!.isEmpty) {
      throw StateError('No active organization session');
    }
    await _repository.registerBaseStation(
      orgId: _currentOrgId!,
      baseId: baseId,
      displayName: displayName,
      location: location,
      latitude: latitude,
      longitude: longitude,
    );
    await loadBaseStations();
  }

  /// Update base station details.
  Future<void> updateBaseStation({
    required String baseId,
    required String displayName,
    String? location,
    double? latitude,
    double? longitude,
  }) async {
    if (_currentOrgId == null || _currentOrgId!.isEmpty) {
      throw StateError('No active organization session');
    }
    await _repository.updateBaseStation(
      orgId: _currentOrgId!,
      baseId: baseId,
      displayName: displayName,
      location: location,
      latitude: latitude,
      longitude: longitude,
    );
    await loadBaseStations();
  }

  /// Delete / Unregister base station.
  Future<void> deleteBaseStation(String baseId) async {
    if (_currentOrgId == null || _currentOrgId!.isEmpty) {
      throw StateError('No active organization session');
    }
    await _repository.deleteBaseStation(orgId: _currentOrgId!, baseId: baseId);
    await loadBaseStations();
  }

  /// Sends a command to a Base Station and yields real-time command statuses.
  Stream<String> sendCommand({
    required String baseId,
    required String command,
    required String requestedBy,
  }) {
    if (_currentOrgId == null || _currentOrgId!.isEmpty) {
      throw StateError('No active organization session');
    }
    return _repository.sendCommand(
      orgId: _currentOrgId!,
      baseId: baseId,
      command: command,
      requestedBy: requestedBy,
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _freshnessTimer?.cancel();
    super.dispose();
  }
}
