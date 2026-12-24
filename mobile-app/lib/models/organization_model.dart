class OrganizationDetails {
  const OrganizationDetails({
    required this.name,
    required this.contactPerson,
    required this.contactEmail,
    required this.loginEmail,
    this.contactPhone = '',
    this.notes = '',
    this.createdAt,
    this.updatedAt,
  });

  final String name;
  final String contactPerson;
  final String contactEmail;
  final String loginEmail;
  final String contactPhone;
  final String notes;
  final int? createdAt;
  final int? updatedAt;

  factory OrganizationDetails.fromMap(Map<dynamic, dynamic> map) {
    return OrganizationDetails(
      name: map['name'] as String? ?? '',
      contactPerson: map['contactPerson'] as String? ?? '',
      contactEmail: map['contactEmail'] as String? ?? '',
      loginEmail: map['loginEmail'] as String? ?? '',
      contactPhone: map['contactPhone'] as String? ?? map['contactNumber'] as String? ?? '',
      notes: map['notes'] as String? ?? '',
      createdAt: map['createdAt'] as int?,
      updatedAt: map['updatedAt'] as int?,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'contactPerson': contactPerson,
        'contactEmail': contactEmail,
        'loginEmail': loginEmail,
        'contactPhone': contactPhone,
        'notes': notes,
        if (createdAt != null) 'createdAt': createdAt,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };
}

class OrganizationCredentials {
  const OrganizationCredentials({
    required this.passwordSalt,
    required this.passwordHash,
    required this.passwordAlgorithm,
    required this.passwordIterations,
    this.createdAt,
    this.updatedAt,
  });

  final String passwordSalt;
  final String passwordHash;
  final String passwordAlgorithm;
  final int passwordIterations;
  final int? createdAt;
  final int? updatedAt;

  factory OrganizationCredentials.fromMap(Map<dynamic, dynamic> map) {
    return OrganizationCredentials(
      passwordSalt: map['passwordSalt'] as String? ?? '',
      passwordHash: map['passwordHash'] as String? ?? '',
      passwordAlgorithm: map['passwordAlgorithm'] as String? ?? '',
      passwordIterations: (map['passwordIterations'] as num?)?.toInt() ?? 0,
      createdAt: map['createdAt'] as int?,
      updatedAt: map['updatedAt'] as int?,
    );
  }

  Map<String, dynamic> toMap() => {
        'passwordSalt': passwordSalt,
        'passwordHash': passwordHash,
        'passwordAlgorithm': passwordAlgorithm,
        'passwordIterations': passwordIterations,
        if (createdAt != null) 'createdAt': createdAt,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };
}

class OrganizationModel {
  const OrganizationModel({
    required this.orgId,
    required this.details,
    required this.isActive,
    this.credentials,
    this.memberCount = 0,
    this.baseCount = 0,
    this.aruCount = 0,
  });

  final String orgId;
  final OrganizationDetails details;
  final bool isActive;
  final OrganizationCredentials? credentials;
  final int memberCount;
  final int baseCount;
  final int aruCount;

  bool get hasPassword =>
      credentials != null &&
      credentials!.passwordHash.isNotEmpty &&
      credentials!.passwordSalt.isNotEmpty;
}
