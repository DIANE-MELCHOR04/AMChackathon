enum UserRole { superAdmin, courseAdmin, teacher }

class User {
  final String id;
  final String name;
  final String email;
  final UserRole role;
  final String? courseId;

  const User({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.courseId,
  });
}
