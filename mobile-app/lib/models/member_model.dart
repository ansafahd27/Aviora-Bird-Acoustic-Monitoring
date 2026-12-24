class MemberModel {
  const MemberModel({
    required this.memberId,
    required this.organizationId,
    required this.name,
    required this.username,
    required this.role,
    required this.isActive,
    this.createdAt,
  });

  final String memberId;
  final String organizationId;
  final String name;
  final String username;
  final String role;
  final bool isActive;
  final int? createdAt;

  String get email => username;

  factory MemberModel.fromJson(Map<String, dynamic> json, String orgId) =>
      MemberModel(
        memberId: (json['memberId'] ?? json['id'] ?? '').toString(),
        organizationId: orgId,
        name: (json['displayName'] ?? json['name'] ?? '').toString(),
        username: (json['username'] ?? json['email'] ?? '').toString(),
        role: (json['role'] ?? 'researcher').toString(),
        isActive:
            json['active'] == true ||
            (json['status'] is Map && json['status']['active'] == true),
        createdAt: (json['createdAt'] as num?)?.toInt(),
      );
}
