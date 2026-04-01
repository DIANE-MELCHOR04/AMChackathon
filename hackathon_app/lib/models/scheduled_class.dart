import 'room.dart';
import 'subject.dart';
import 'teacher.dart';
import 'section.dart';

class ScheduledClass {
  final Room room;
  final Teacher teacher;
  final Subject subject;
  final Section section; // Added section
  final int day;
  final TimeSlot timeSlot;

  ScheduledClass({
    required this.room,
    required this.teacher,
    required this.subject,
    required this.section,
    required this.day,
    required this.timeSlot,
  });
}
