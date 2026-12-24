enum AccountType { organization, member }

/// Represents an active authenticated session in the Aviora mobile application.
class AppSession {
  const AppSession({
    required this.accountType,
    required this.accountId,
    required this.organizationId,
    required this.displayName,
    required this.email,
    this.role = '',
  });

  final AccountType accountType;

  /// For organization: orgId. For member: memberId.
  final String accountId;

  /// The parent organization ID (always orgId).
  final String organizationId;

  /// Display name shown in UI headers and profile.
  final String displayName;

  /// Contact / Login email.
  final String email;
  final String role;

  bool get isOrganization => accountType == AccountType.organization;
  bool get isMember => accountType == AccountType.member;

  Map<String, dynamic> toJson() => {
    'accountType': accountType.name,
    'accountId': accountId,
    'organizationId': organizationId,
    'displayName': displayName,
    'email': email,
    'role': role,
  };

  factory AppSession.fromJson(Map<String, dynamic> json) {
    return AppSession(
      accountType: json['accountType'] == 'member'
          ? AccountType.member
          : AccountType.organization,
      accountId: json['accountId'] as String? ?? '',
      organizationId: json['organizationId'] as String? ?? '',
      displayName: json['displayName'] as String? ?? '',
      email: json['email'] as String? ?? '',
      role: json['role'] as String? ?? '',
    );
  }
}
