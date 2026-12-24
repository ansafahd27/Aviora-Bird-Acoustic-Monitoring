import '../../models/app_session_model.dart';

/// Prototype UI-level permission checks.
/// NOTE: These client-side controls are for prototype UX flow and not secure server authorization.
class AppPermissions {
  /// Whether the user can edit organization-wide details (name, contact, etc.)
  static bool canEditOrganization(AppSession? session) {
    return session?.accountType == AccountType.organization;
  }

  /// Whether the user can view the organization's member list
  static bool canViewMemberList(AppSession? session) {
    return session?.accountType == AccountType.organization;
  }

  /// Whether the user can create, edit, or deactivate organization members
  static bool canManageMembers(AppSession? session) {
    return session?.accountType == AccountType.organization;
  }

  /// Whether the user can change organization-level login credentials
  static bool canChangeOrganizationPassword(AppSession? session) {
    return session?.accountType == AccountType.organization;
  }

  /// Whether the user can change the ARU BLE security password.
  /// Restricted to Organization Administrator.
  static bool canManageBleSecurity(AppSession? session) {
    return session?.accountType == AccountType.organization;
  }

  /// Whether the user can send administrative commands to Base Stations (restart, reset provisioning)
  static bool canManageBaseStation(AppSession? session) {
    return session?.accountType == AccountType.organization;
  }

  /// Both Organization and Member accounts can operate devices, view recordings, configure schedules.
  static bool canAccessDeviceOperations(AppSession? session) {
    return session != null;
  }
}
