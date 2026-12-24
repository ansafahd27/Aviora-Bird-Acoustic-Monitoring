import '../models/member_model.dart';
import 'api/api_service.dart';

class MemberRepository {
  MemberRepository({ApiService? apiService})
    : _api = apiService ?? ApiService();

  final ApiService _api;

  Future<List<MemberModel>> fetchMembers(String organizationId) =>
      _api.fetchMembers(organizationId);

  Future<void> createMember({
    required String organizationId,
    required String username,
    required String displayName,
    required String role,
  }) => _api.createMember(
    organizationId: organizationId,
    username: username,
    displayName: displayName,
    role: role,
  );

  Future<void> updateMember({
    required String organizationId,
    required String memberId,
    required String username,
    required String displayName,
  }) => _api.updateMember(
    organizationId: organizationId,
    memberId: memberId,
    username: username,
    displayName: displayName,
  );

  Future<void> assignMemberRole({
    required String organizationId,
    required String memberId,
    required String role,
  }) => _api.assignMemberRole(
    organizationId: organizationId,
    memberId: memberId,
    role: role,
  );

  Future<void> setMemberStatus({
    required String organizationId,
    required String memberId,
    required bool active,
  }) => _api.setMemberStatus(
    organizationId: organizationId,
    memberId: memberId,
    active: active,
  );

  Future<void> invitePasswordReset({
    required String organizationId,
    required String memberId,
  }) => _api.inviteMemberPasswordReset(
    organizationId: organizationId,
    memberId: memberId,
  );
}
