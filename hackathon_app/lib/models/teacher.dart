class Teacher {
  final String id;
  final String name;
  final List<String> expertiseSubjectIds;
  final String courseId;
  final List<int> availableDays;
  final List<TimeSlot> availableTimeSlots;

  const Teacher({
    required this.id,
    required this.name,
    required this.expertiseSubjectIds,
    required this.courseId,
    required this.availableDays,
    required this.availableTimeSlots,
  });
}

class TimeSlot {
  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;

  const TimeSlot({
    required this.startHour,
    this.startMinute = 0,
    required this.endHour,
    this.endMinute = 0,
  });

  int get _startInMinutes => startHour * 60 + startMinute;
  int get _endInMinutes => endHour * 60 + endMinute;

  bool overlaps(TimeSlot other) {
    return _startInMinutes < other._endInMinutes && other._startInMinutes < _endInMinutes;
  }
}
