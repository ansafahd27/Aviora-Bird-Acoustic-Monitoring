import 'package:flutter/foundation.dart';

import '../models/member_model.dart';
import '../services/member_repository.dart';

class MemberProvider extends ChangeNotifier {
  MemberProvider({MemberRepository? repository})
    : _repository = repository ?? MemberRepository();

  final MemberRepository _repository;

  List<MemberModel> _members = [];
  bool _isLoading = false;
  String? _errorMessage;
  String? _currentOrgId;

  List<MemberModel> get members => _members;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  void setOrganization(String orgId) {
    if (_currentOrgId == orgId) {
      loadMembers();
      return;
    }
    _currentOrgId = orgId;
    _members = [];
    loadMembers();
  }

  Future<void> loadMembers() async {
    final organizationId = _currentOrgId;
    if (organizationId == null || organizationId.isEmpty) return;
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _members = await _repository.fetchMembers(organizationId);
    } catch (error) {
      _errorMessage = error.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> createMember({
    required String username,
    required String displayName,
    required String role,
  }) async {
    final organizationId = _requireOrganization();
    await _runMutation(
      () => _repository.createMember(
        organizationId: organizationId,
        username: username,
        displayName: displayName,
        role: role,
      ),
    );
  }

  Future<void> updateMember({
    required String memberId,
    required String username,
    required String displayName,
    required String role,
  }) async {
    final organizationId = _requireOrganization();
    await _runMutation(() async {
      await _repository.updateMember(
        organizationId: organizationId,
        memberId: memberId,
        username: username,
        displayName: displayName,
      );
      await _repository.assignMemberRole(
        organizationId: organizationId,
        memberId: memberId,
        role: role,
      );
    });
  }

  Future<void> setMemberStatus({
    required String memberId,
    required bool active,
  }) async {
    final organizationId = _requireOrganization();
    await _runMutation(
      () => _repository.setMemberStatus(
        organizationId: organizationId,
        memberId: memberId,
        active: active,
      ),
    );
  }

  Future<void> invitePasswordReset(String memberId) async {
    final organizationId = _requireOrganization();
    await _runMutation(
      () => _repository.invitePasswordReset(
        organizationId: organizationId,
        memberId: memberId,
      ),
    );
  }

  String _requireOrganization() {
    final organizationId = _currentOrgId;
    if (organizationId == null || organizationId.isEmpty) {
      throw StateError('No active organization.');
    }
    return organizationId;
  }

  Future<void> _runMutation(Future<void> Function() mutation) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await mutation();
      await loadMembers();
    } catch (error) {
      _errorMessage = error.toString();
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
