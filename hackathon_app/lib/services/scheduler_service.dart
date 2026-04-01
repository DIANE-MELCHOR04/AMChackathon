import '../models/room.dart';
import '../models/subject.dart';
import '../models/teacher.dart';
import '../models/section.dart';
import '../models/scheduled_class.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

class SchedulerService {
  List<ScheduledClass> _schedule = [];

  List<ScheduledClass> get schedule => _schedule;

  static const _storageKey = 'roomsync_schedule_v1';
  static const _firestoreCollection = 'schedules';

  void setSchedule(List<ScheduledClass> next) {
    _schedule = next;
    _saveToLocal();
  }

  Future<void> loadFromLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.trim().isEmpty) return;

    final decoded = jsonDecode(raw);
    if (decoded is! List) return;

    _schedule = decoded
        .whereType<Map<String, dynamic>>()
        .map(_scheduledClassFromJson)
        .toList();
  }

  Future<void> _saveToLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_schedule.map(_scheduledClassToJson).toList());
    await prefs.setString(_storageKey, encoded);
  }

  void clearSchedule() {
    _schedule = [];
    _saveToLocal();
  }

  void removeSchedule(int index) {
    if (index >= 0 && index < _schedule.length) {
      _schedule.removeAt(index);
      _saveToLocal();
    }
  }

  Future<String?> addManualSchedule({
    required Room room,
    required Teacher teacher,
    required Subject subject,
    required Section section,
    required int day,
    required TimeSlot slot,
    String? courseId,
  }) {
    // Conflict Detection: Room
    if (!isRoomAvailable(room, day, slot)) {
      return Future.value("Conflict: Room ${room.name} is already occupied at this time.");
    }

    // Conflict Detection: Teacher
    if (!isTeacherAvailable(teacher, day, slot)) {
      return Future.value("Conflict: Teacher ${teacher.name} has a schedule conflict.");
    }

    // Conflict Detection: Section (Students can't be in two places at once)
    if (!isSectionAvailable(section, day, slot)) {
      return Future.value("Conflict: Section ${section.name} is already in another class at this time.");
    }

    _schedule.add(ScheduledClass(
      room: room,
      teacher: teacher,
      subject: subject,
      section: section,
      day: day,
      timeSlot: slot,
    ));
    _saveToLocal();

    // Firestore sync (best-effort)
    return _trySyncToFirestore(
      room: room,
      teacher: teacher,
      subject: subject,
      section: section,
      day: day,
      slot: slot,
      courseId: courseId,
    );
  }

  Future<String?> _trySyncToFirestore({
    required Room room,
    required Teacher teacher,
    required Subject subject,
    required Section section,
    required int day,
    required TimeSlot slot,
    String? courseId,
  }) async {
    try {
      if (Firebase.apps.isEmpty) return null;

      final startMinutes = slot.startHour * 60 + slot.startMinute;
      final endMinutes = slot.endHour * 60 + slot.endMinute;

      await FirebaseFirestore.instance.collection(_firestoreCollection).add({
        'courseId': courseId ?? subject.courseId,
        'teacherName': teacher.name,
        'subjectName': subject.name,
        'roomName': room.name,
        'sectionName': section.name,
        'dayIndex': day,
        'day': _dayName(day).toLowerCase(),
        'startTime': _formatMinutes(startMinutes),
        'endTime': _formatMinutes(endMinutes),
        'startMinutes': startMinutes,
        'endMinutes': endMinutes,
        'createdAt': FieldValue.serverTimestamp(),
      });
      return null;
    } catch (e) {
      return 'Saved locally, but failed to sync to Firestore: $e';
    }
  }

  Future<bool> loadFromFirestore({String? courseId}) async {
    try {
      if (Firebase.apps.isEmpty) return false;

      Query query = FirebaseFirestore.instance.collection(_firestoreCollection);
      if (courseId != null && courseId.trim().isNotEmpty) {
        query = query.where('courseId', isEqualTo: courseId);
      }

      final snap = await query.get();
      final items = snap.docs.map((d) {
        final m = d.data() as Map<String, dynamic>;
        final day = (m['dayIndex'] as num?)?.toInt() ?? 1;
        final startMin = (m['startMinutes'] as num?)?.toInt() ?? 480;
        final endMin = (m['endMinutes'] as num?)?.toInt() ?? (480 + 60);

        TimeSlot slotFromMinutes(int s, int e) {
          return TimeSlot(
            startHour: s ~/ 60,
            startMinute: s % 60,
            endHour: e ~/ 60,
            endMinute: e % 60,
          );
        }

        return ScheduledClass(
          room: Room(id: 'fs_room_${m['roomName']}', name: (m['roomName'] ?? '').toString(), capacity: 0, equipment: const []),
          teacher: Teacher(
            id: 'fs_teacher_${m['teacherName']}',
            name: (m['teacherName'] ?? '').toString(),
            expertiseSubjectIds: const [],
            courseId: (m['courseId'] ?? '').toString(),
            availableDays: const [1, 2, 3, 4, 5, 6],
            availableTimeSlots: const [],
          ),
          subject: Subject(
            id: 'fs_subject_${m['subjectName']}',
            name: (m['subjectName'] ?? '').toString(),
            units: 3,
            requirements: const [],
            courseId: (m['courseId'] ?? '').toString(),
          ),
          section: Section(
            id: 'fs_section_${m['sectionName']}',
            name: (m['sectionName'] ?? '').toString(),
            courseId: (m['courseId'] ?? '').toString(),
          ),
          day: day,
          timeSlot: slotFromMinutes(startMin, endMin),
        );
      }).toList();

      if (items.isNotEmpty) {
        setSchedule(items);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static String _dayName(int dayIndex) {
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final i = dayIndex.clamp(1, 7) - 1;
    return days[i];
  }

  static String _formatMinutes(int totalMinutes) {
    final hour24 = totalMinutes ~/ 60;
    final minute = totalMinutes % 60;
    final period = hour24 >= 12 ? 'PM' : 'AM';
    final hour12 = (hour24 % 12) == 0 ? 12 : (hour24 % 12);
    final m = minute.toString().padLeft(2, '0');
    return '$hour12:$m $period';
  }

  bool isRoomAvailable(Room room, int day, TimeSlot slot) {
    return !_schedule.any((sc) =>
        sc.room.name == room.name && 
        sc.day == day && 
        sc.timeSlot.overlaps(slot));
  }

  bool isTeacherAvailable(Teacher teacher, int day, TimeSlot slot) {
    return !_schedule.any((sc) =>
        sc.teacher.name == teacher.name && 
        sc.day == day && 
        sc.timeSlot.overlaps(slot));
  }

  bool isSectionAvailable(Section section, int day, TimeSlot slot) {
    return !_schedule.any((sc) =>
        sc.section.name == section.name && 
        sc.day == day && 
        sc.timeSlot.overlaps(slot));
  }

  // ---- AI-ish suggestions (rule-based) ----
  List<ScheduledClass> findTeacherOrRoomConflicts({
    required Teacher teacher,
    required Room room,
    required int day,
    required TimeSlot slot,
  }) {
    return _schedule.where((sc) {
      if (sc.day != day) return false;
      final sameTeacher = sc.teacher.name == teacher.name;
      final sameRoom = sc.room.name == room.name;
      if (!(sameTeacher || sameRoom)) return false;
      return sc.timeSlot.overlaps(slot);
    }).toList();
  }

  bool hasTeacherOrRoomConflict({
    required Teacher teacher,
    required Room room,
    required int day,
    required TimeSlot slot,
  }) {
    return findTeacherOrRoomConflicts(
      teacher: teacher,
      room: room,
      day: day,
      slot: slot,
    ).isNotEmpty;
  }

  List<TimeSlot> suggestAlternativeTimeSlots({
    required Teacher teacher,
    required Room room,
    required int day,
    required TimeSlot desiredSlot,
    int dayStartMinutes = 8 * 60,
    int dayEndMinutes = 17 * 60,
    int stepMinutes = 30,
    int maxSuggestions = 6,
  }) {
    final desiredStart = desiredSlot.startHour * 60 + desiredSlot.startMinute;
    final desiredEnd = desiredSlot.endHour * 60 + desiredSlot.endMinute;
    final duration = desiredEnd - desiredStart;
    if (duration <= 0) return const [];

    // Teacher must be available on that day
    if (teacher.availableDays.isNotEmpty && !teacher.availableDays.contains(day)) return const [];

    // Availability windows: if teacher has explicit windows use them; else default to full day.
    final teacherWindows = teacher.availableTimeSlots.isNotEmpty
        ? teacher.availableTimeSlots
            .map((ts) => _Interval(
                  ts.startHour * 60 + ts.startMinute,
                  ts.endHour * 60 + ts.endMinute,
                ))
            .where((w) => w.end > w.start)
            .toList()
        : <_Interval>[ _Interval(dayStartMinutes, dayEndMinutes) ];

    // Busy intervals from either teacher OR room (union).
    final busy = <_Interval>[];
    for (final sc in _schedule.where((sc) => sc.day == day)) {
      if (sc.teacher.name == teacher.name || sc.room.name == room.name) {
        final s = sc.timeSlot.startHour * 60 + sc.timeSlot.startMinute;
        final e = sc.timeSlot.endHour * 60 + sc.timeSlot.endMinute;
        if (e > s) busy.add(_Interval(s, e));
      }
    }
    final mergedBusy = _mergeIntervals(busy);

    // For each teacher window, subtract busy intervals => free segments.
    final freeSegments = <_Interval>[];
    for (final w in teacherWindows) {
      freeSegments.addAll(_subtractIntervals(w, mergedBusy));
    }

    // Generate candidate slots from free segments, aligned to stepMinutes.
    final suggestions = <TimeSlot>[];
    for (final seg in freeSegments) {
      int start = _ceilToStep(seg.start, stepMinutes);
      while (start + duration <= seg.end) {
        final candidate = _intervalToTimeSlot(_Interval(start, start + duration));

        if (isTeacherAvailable(teacher, day, candidate) && isRoomAvailable(room, day, candidate)) {
          if (!(start == desiredStart && start + duration == desiredEnd)) {
            suggestions.add(candidate);
          }
        }

        if (suggestions.length >= maxSuggestions) return suggestions;
        start += stepMinutes;
      }
    }

    return suggestions;
  }

  static int _ceilToStep(int minutes, int step) {
    if (step <= 1) return minutes;
    final r = minutes % step;
    return r == 0 ? minutes : (minutes + (step - r));
  }

  static TimeSlot _intervalToTimeSlot(_Interval i) {
    return TimeSlot(
      startHour: i.start ~/ 60,
      startMinute: i.start % 60,
      endHour: i.end ~/ 60,
      endMinute: i.end % 60,
    );
  }

  static List<_Interval> _mergeIntervals(List<_Interval> intervals) {
    if (intervals.isEmpty) return const [];
    final sorted = [...intervals]..sort((a, b) => a.start.compareTo(b.start));
    final out = <_Interval>[sorted.first];
    for (final cur in sorted.skip(1)) {
      final last = out.last;
      if (cur.start <= last.end) {
        out[out.length - 1] = _Interval(last.start, cur.end > last.end ? cur.end : last.end);
      } else {
        out.add(cur);
      }
    }
    return out;
  }

  static List<_Interval> _subtractIntervals(_Interval window, List<_Interval> busy) {
    var segments = <_Interval>[window];
    for (final b in busy) {
      final next = <_Interval>[];
      for (final s in segments) {
        if (b.end <= s.start || s.end <= b.start) {
          next.add(s);
          continue;
        }
        if (b.start > s.start) next.add(_Interval(s.start, b.start));
        if (b.end < s.end) next.add(_Interval(b.end, s.end));
      }
      segments = next;
      if (segments.isEmpty) break;
    }
    return segments.where((s) => s.end > s.start).toList();
  }

  Map<String, dynamic> getRoomUtilizationReport(String roomName) {
    var roomClasses = _schedule.where((sc) => sc.room.name == roomName).toList();
    int totalMinutes = roomClasses.fold(0, (sum, sc) {
      int duration = (sc.timeSlot.endHour * 60 + sc.timeSlot.endMinute) - (sc.timeSlot.startHour * 60 + sc.timeSlot.startMinute);
      return sum + duration;
    });
    
    // Assuming 50 hours (3000 minutes) per week
    double utilityPercentage = (totalMinutes / 3000) * 100;

    return {
      'roomName': roomName,
      'totalHours': (totalMinutes / 60).toStringAsFixed(1),
      'utility': utilityPercentage,
      'classes': roomClasses,
    };
  }

  Map<String, dynamic> getTeacherLoadReport(String teacherName) {
    var teacherClasses = _schedule.where((sc) => sc.teacher.name == teacherName).toList();
    int totalUnits = teacherClasses.fold(0, (sum, sc) => sum + sc.subject.units);
    
    return {
      'teacher': teacherName,
      'totalUnits': totalUnits,
      'classes': teacherClasses,
    };
  }

  String generateCsvExport() {
    StringBuffer buffer = StringBuffer();
    buffer.writeln("Day,Time,Section,Subject,Teacher,Room");
    final days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    
    for (var sc in _schedule) {
      buffer.writeln("${days[sc.day - 1]},${sc.timeSlot.startHour}:${sc.timeSlot.startMinute}-${sc.timeSlot.endHour}:${sc.timeSlot.endMinute},${sc.section.name},${sc.subject.name},${sc.teacher.name},${sc.room.name}");
    }
    return buffer.toString();
  }

  // ---- Serialization helpers (local persistence) ----
  static Map<String, dynamic> _scheduledClassToJson(ScheduledClass sc) {
    return {
      'day': sc.day,
      'timeSlot': {
        'startHour': sc.timeSlot.startHour,
        'startMinute': sc.timeSlot.startMinute,
        'endHour': sc.timeSlot.endHour,
        'endMinute': sc.timeSlot.endMinute,
      },
      'room': {
        'id': sc.room.id,
        'name': sc.room.name,
        'capacity': sc.room.capacity,
        'equipment': sc.room.equipment.map((e) => e.name).toList(),
      },
      'teacher': {
        'id': sc.teacher.id,
        'name': sc.teacher.name,
        'expertiseSubjectIds': sc.teacher.expertiseSubjectIds,
        'courseId': sc.teacher.courseId,
        'availableDays': sc.teacher.availableDays,
        'availableTimeSlots': sc.teacher.availableTimeSlots
            .map((ts) => {
                  'startHour': ts.startHour,
                  'startMinute': ts.startMinute,
                  'endHour': ts.endHour,
                  'endMinute': ts.endMinute,
                })
            .toList(),
      },
      'subject': {
        'id': sc.subject.id,
        'name': sc.subject.name,
        'units': sc.subject.units,
        'requirements': sc.subject.requirements.map((r) => r.name).toList(),
        'courseId': sc.subject.courseId,
      },
      'section': {
        'id': sc.section.id,
        'name': sc.section.name,
        'courseId': sc.section.courseId,
      },
    };
  }

  static ScheduledClass _scheduledClassFromJson(Map<String, dynamic> map) {
    final ts = map['timeSlot'] as Map<String, dynamic>;
    final roomMap = map['room'] as Map<String, dynamic>;
    final teacherMap = map['teacher'] as Map<String, dynamic>;
    final subjectMap = map['subject'] as Map<String, dynamic>;
    final sectionMap = map['section'] as Map<String, dynamic>;

    final room = Room(
      id: (roomMap['id'] ?? '').toString(),
      name: (roomMap['name'] ?? '').toString(),
      capacity: (roomMap['capacity'] as num?)?.toInt() ?? 0,
      equipment: ((roomMap['equipment'] as List?) ?? const [])
          .whereType<String>()
          .map((s) => RoomEquipment.values.firstWhere(
                (e) => e.name == s,
                orElse: () => RoomEquipment.whiteboard,
              ))
          .toList(),
    );

    final teacher = Teacher(
      id: (teacherMap['id'] ?? '').toString(),
      name: (teacherMap['name'] ?? '').toString(),
      expertiseSubjectIds: ((teacherMap['expertiseSubjectIds'] as List?) ?? const []).map((e) => e.toString()).toList(),
      courseId: (teacherMap['courseId'] ?? '').toString(),
      availableDays: ((teacherMap['availableDays'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
      availableTimeSlots: ((teacherMap['availableTimeSlots'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => TimeSlot(
                startHour: ((m['startHour'] as num?)?.toInt() ?? 8),
                startMinute: ((m['startMinute'] as num?)?.toInt() ?? 0),
                endHour: ((m['endHour'] as num?)?.toInt() ?? 9),
                endMinute: ((m['endMinute'] as num?)?.toInt() ?? 0),
              ))
          .toList(),
    );

    final subject = Subject(
      id: (subjectMap['id'] ?? '').toString(),
      name: (subjectMap['name'] ?? '').toString(),
      units: (subjectMap['units'] as num?)?.toInt() ?? 0,
      requirements: ((subjectMap['requirements'] as List?) ?? const [])
          .whereType<String>()
          .map((s) => SubjectRequirement.values.firstWhere(
                (r) => r.name == s,
                orElse: () => SubjectRequirement.lecture,
              ))
          .toList(),
      courseId: (subjectMap['courseId'] ?? '').toString(),
    );

    final section = Section(
      id: (sectionMap['id'] ?? '').toString(),
      name: (sectionMap['name'] ?? '').toString(),
      courseId: (sectionMap['courseId'] ?? '').toString(),
    );

    final timeSlot = TimeSlot(
      startHour: ((ts['startHour'] as num?)?.toInt() ?? 8),
      startMinute: ((ts['startMinute'] as num?)?.toInt() ?? 0),
      endHour: ((ts['endHour'] as num?)?.toInt() ?? 9),
      endMinute: ((ts['endMinute'] as num?)?.toInt() ?? 0),
    );

    return ScheduledClass(
      room: room,
      teacher: teacher,
      subject: subject,
      section: section,
      day: (map['day'] as num?)?.toInt() ?? 1,
      timeSlot: timeSlot,
    );
  }
}

class _Interval {
  final int start;
  final int end;
  const _Interval(this.start, this.end);
}
