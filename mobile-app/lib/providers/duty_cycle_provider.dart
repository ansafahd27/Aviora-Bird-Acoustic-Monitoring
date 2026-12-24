import 'package:flutter/foundation.dart';
import '../models/duty_cycle.dart';
import '../models/duty_cycle_configuration.dart';
import '../services/duty_cycle/duty_cycle_service.dart';

class DutyCycleProvider extends ChangeNotifier {
  DutyCycleProvider({DutyCycleService? service})
      : _service = service ?? DutyCycleService();

  final DutyCycleService _service;

  DutyCycleConfiguration? _configuration;
  List<DutyCycle> _draftCycles = [];
  bool _isLoading = false;
  bool _hasPendingChanges = false;
  String? _errorMessage;

  DutyCycleConfiguration? get configuration => _configuration;
  List<DutyCycle> get draftCycles => _draftCycles;
  bool get isLoading => _isLoading;
  bool get hasPendingChanges => _hasPendingChanges;
  String? get errorMessage => _errorMessage;

  Future<void> loadConfiguration(String aruId) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _configuration = await _service.getConfiguration(aruId);
      _draftCycles = List<DutyCycle>.from(_configuration?.cycles ?? []);
      _hasPendingChanges = false;
    } catch (e) {
      _errorMessage = 'Failed to load duty cycle configuration: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void toggleCycle(String cycleId, bool enabled) {
    final index = _draftCycles.indexWhere((c) => c.id == cycleId);
    if (index >= 0) {
      final updated = _draftCycles[index].copyWith(enabled: enabled);
      _draftCycles[index] = updated;
      _hasPendingChanges = true;
      notifyListeners();
    }
  }

  void updateCycle(DutyCycle cycle) {
    final index = _draftCycles.indexWhere((c) => c.id == cycle.id);
    if (index >= 0) {
      _draftCycles[index] = cycle;
    } else {
      _draftCycles.add(cycle);
    }
    _hasPendingChanges = true;
    notifyListeners();
  }

  void deleteCycle(String cycleId) {
    _draftCycles.removeWhere((c) => c.id == cycleId);
    _hasPendingChanges = true;
    notifyListeners();
  }

  void addCycle(DutyCycle cycle) {
    _draftCycles.add(cycle);
    _hasPendingChanges = true;
    notifyListeners();
  }

  Future<bool> saveConfiguration(String aruId) async {
    _isLoading = true;
    notifyListeners();

    try {
      final newVersion = (_configuration?.version ?? 0) + 1;
      final newConfig = DutyCycleConfiguration(
        cycles: List.unmodifiable(_draftCycles),
        version: newVersion,
        appliedVersion: newVersion,
        updatedAt: DateTime.now(),
        isDemo: true,
      );
      await _service.saveConfiguration(aruId, newConfig);
      _configuration = newConfig;
      _hasPendingChanges = false;
      return true;
    } catch (e) {
      _errorMessage = 'Failed to save configuration: $e';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
