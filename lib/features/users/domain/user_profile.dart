import 'package:cloud_firestore/cloud_firestore.dart';

enum UserRole { admin, manager, supervisor, worker, client }

extension UserRoleX on UserRole {
  String get value => name;
  String get label => switch (this) {
        UserRole.admin => 'Administrador',
        UserRole.manager => 'Gestor',
        UserRole.supervisor => 'Supervisor',
        UserRole.worker => 'Trabajador',
        UserRole.client => 'Cliente',
      };

  static UserRole? fromValue(Object? raw) {
    for (final role in UserRole.values) {
      if (role.value == raw) return role;
    }
    return null;
  }
}

class UserProfile {
  const UserProfile({
    required this.uid,
    required this.fullName,
    required this.email,
    required this.role,
    required this.isActive,
    this.createdAt,
    this.updatedAt,
    this.createdBy,
    this.phoneNumber,
    this.lastLoginAt,
  });

  final String uid;
  final String fullName;
  final String email;
  final UserRole? role;
  final bool isActive;
  final Timestamp? createdAt;
  final Timestamp? updatedAt;
  final String? createdBy;
  final String? phoneNumber;
  final Timestamp? lastLoginAt;

  /// Builds a profile from the minimal `user_directory` projection. It has no
  /// email, phone or audit fields by design.
  factory UserProfile.fromDirectory(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return UserProfile(
      uid: data['uid'] as String? ?? doc.id,
      fullName: data['fullName'] as String? ?? 'Usuario',
      email: '',
      role: UserRoleX.fromValue(data['role']),
      isActive: data['isActive'] == true,
    );
  }

  factory UserProfile.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data()!;
    return UserProfile(
      uid: data['uid'] as String? ?? doc.id,
      fullName: data['fullName'] as String? ?? '',
      email: data['email'] as String? ?? '',
      role: UserRoleX.fromValue(data['role']),
      isActive: data['isActive'] as bool? ?? false,
      createdAt: data['createdAt'] as Timestamp?,
      updatedAt: data['updatedAt'] as Timestamp?,
      createdBy: data['createdBy'] as String?,
      phoneNumber: data['phoneNumber'] as String?,
      lastLoginAt: data['lastLoginAt'] as Timestamp?,
    );
  }
}
