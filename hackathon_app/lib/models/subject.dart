enum SubjectRequirement { lab, lecture, projector }

class Subject {
  final String id;
  final String name;
  final int units;
  final List<SubjectRequirement> requirements;
  final String courseId; // Added courseId

  Subject({
    required this.id,
    required this.name,
    required this.units,
    required this.requirements,
    required this.courseId,
  });
}
