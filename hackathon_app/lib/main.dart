import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'models/room.dart';
import 'models/subject.dart';
import 'models/teacher.dart';
import 'models/user.dart';
import 'models/section.dart';
import 'services/scheduler_service.dart';
import 'dart:async';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FirebaseBootstrapApp());
}

class FirebaseBootstrapApp extends StatelessWidget {
  const FirebaseBootstrapApp({super.key});

  Future<Object?> _initFirebase() async {
    try {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
      return null;
    } catch (e) {
      return e;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Object?>(
      future: _initFirebase(),
      builder: (context, snapshot) {
        // Always show the app; if Firebase failed, show a clear banner instead of a blank page.
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [
              const RoomSyncApp(),
              if (snapshot.connectionState != ConnectionState.done)
                const _TopStatusBanner(
                  color: Colors.blueGrey,
                  text: 'Initializing Firebase…',
                )
              else if (snapshot.data != null)
                _TopStatusBanner(
                  color: Colors.red,
                  text:
                      'Firebase not configured. Run `flutterfire configure` to generate real options.\n'
                      'Error: ${snapshot.data}',
                ),
            ],
          ),
        );
      },
    );
  }
}

class _TopStatusBanner extends StatelessWidget {
  final Color color;
  final String text;

  const _TopStatusBanner({
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: color,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: DefaultTextStyle(
              style: const TextStyle(color: Colors.white, fontSize: 12),
              child: Text(text, textAlign: TextAlign.center),
            ),
          ),
        ),
      ),
    );
  }
}

class RoomSyncApp extends StatelessWidget {
  const RoomSyncApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RoomSync',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blueGrey, brightness: Brightness.light),
        useMaterial3: true,
      ),
      home: const DashboardScreen(
        currentUser: User(
          id: 'U1',
          name: 'BSIT Chair',
          email: 'chair@bsit.edu',
          role: UserRole.courseAdmin,
          courseId: 'C1',
        ),
      ),
    );
  }
}

class DashboardScreen extends StatefulWidget {
  final User currentUser;
  const DashboardScreen({super.key, required this.currentUser});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final SchedulerService _schedulerService = SchedulerService();
  String _activeModule = 'Dashboard';
  bool _loadedLocalSchedule = false;
  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  // Settings state
  String _institutionName = 'Your Institution';
  bool _darkMode = false;
  bool _notificationsEnabled = true;

  // Manual Assignment State (Matching your Firestore Fields)
  String _teacherName = '';
  String _subjectName = '';
  String _roomName = '';
  String _sectionName = '';
  int _dayIndex = 1;
  String _startTime = "10:30 AM";
  String _endTime = "1:00 PM";

  final List<String> _dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

  String getDayName(int day) {
    if (day >= 1 && day <= 6) return _dayNames[day - 1];
    return 'Unknown';
  }

  // Improved parser to handle any format (7:30am, 1:00 PM, etc.)
  Map<String, int> parseTimeToMinutes(String timeStr) {
    timeStr = timeStr.trim().toUpperCase();
    final regExp = RegExp(r'^(\d{1,2})(?::(\d{2}))?\s*([AP]M)?$');
    final match = regExp.firstMatch(timeStr);

    if (match != null) {
      int hour = int.parse(match.group(1)!);
      int minute = match.group(2) != null ? int.parse(match.group(2)!) : 0;
      String? amPm = match.group(3);

      if (amPm == 'PM' && hour < 12) hour += 12;
      if (amPm == 'AM' && hour == 12) hour = 0;
      
      // If no AM/PM, and hour is 1-7, assume PM (e.g., "1:30" -> 1:30 PM)
      if (amPm == null && hour > 0 && hour <= 7) hour += 12;

      return {'hour': hour, 'minute': minute, 'totalMinutes': (hour * 60) + minute};
    }
    return {'hour': 8, 'minute': 0, 'totalMinutes': 480};
  }

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
    });
    _schedulerService.loadFromLocal().then((_) {
      if (!mounted) return;
      // After local load, try pulling from Firestore (if available) so UI matches Firebase Console.
      _schedulerService.loadFromFirestore(courseId: widget.currentUser.courseId).whenComplete(() {
        if (!mounted) return;
        setState(() => _loadedLocalSchedule = true);
      });
    }).catchError((_) {
      if (!mounted) return;
      setState(() => _loadedLocalSchedule = true);
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  String _formatNow(DateTime dt) {
    final hour24 = dt.hour;
    final period = hour24 >= 12 ? 'PM' : 'AM';
    final hour12 = (hour24 % 12) == 0 ? 12 : (hour24 % 12);
    return '${getDayName(dt.weekday)} ${hour12}:${_two(dt.minute)}:${_two(dt.second)} $period';
  }

  String formatMinutesToTime(int totalMinutes) {
    int hour = totalMinutes ~/ 60;
    int minute = totalMinutes % 60;
    final period = hour >= 12 ? 'PM' : 'AM';
    int h = hour % 12;
    if (h == 0) h = 12;
    final m = minute.toString().padLeft(2, '0');
    return "$h:$m $period";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('RoomSync - $_activeModule'),
            Text(
              _formatNow(_now),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      ),
      drawer: Drawer(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            UserAccountsDrawerHeader(
              decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary),
              accountName: Text(widget.currentUser.name),
              accountEmail: Text(widget.currentUser.email),
              currentAccountPicture: const CircleAvatar(backgroundColor: Colors.white, child: Icon(Icons.person, size: 40)),
            ),
            _buildDrawerItem(Icons.dashboard, 'Dashboard'),
            _buildDrawerItem(Icons.book, 'Manage Subjects'),
            _buildDrawerItem(Icons.assignment_ind, 'Teacher Assignments'),
            _buildDrawerItem(Icons.meeting_room, 'Manage Rooms'),
            _buildDrawerItem(Icons.groups, 'Manage Sections'),
            _buildDrawerItem(Icons.add_task, 'Schedule Management'),
            _buildDrawerItem(Icons.event_available, 'Room Availability'),
            _buildDrawerItem(Icons.assessment, 'Reports'),
            const Divider(),
            _buildDrawerItem(Icons.settings, 'Settings'),
          ],
        ),
      ),
      body: !_loadedLocalSchedule
          ? const Center(child: CircularProgressIndicator())
          : _buildActiveModule(),
    );
  }

  Widget _buildDrawerItem(IconData icon, String title) {
    bool isSelected = _activeModule == title;
    return ListTile(
      leading: Icon(icon, color: isSelected ? Theme.of(context).colorScheme.primary : null),
      title: Text(title, style: TextStyle(fontWeight: isSelected ? FontWeight.bold : null)),
      selected: isSelected,
      onTap: () {
        setState(() => _activeModule = title);
        Navigator.pop(context);
      },
    );
  }

  Widget _buildActiveModule() {
    switch (_activeModule) {
      case 'Manage Subjects': return _buildManageSubjects();
      case 'Teacher Assignments': return _buildManualAssignment();
      case 'Manage Rooms': return _buildManageRooms();
      case 'Manage Sections': return _buildManageSections();
      case 'Schedule Management': return _buildScheduleManagement();
      case 'Room Availability': return _buildRoomAvailability();
      case 'Reports': return _buildReports();
      case 'Settings': return _buildSettings();
      case 'Dashboard':
      default: return _buildDashboard();
    }
  }

  // --- MODULE: DASHBOARD ---
  Widget _buildDashboard() {
    final scheduledRooms = _schedulerService.schedule.map((sc) => sc.room.name).toSet().toList();
    final scheduledSections = _schedulerService.schedule.map((sc) => sc.section.name).toSet().toList();
    
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _statCard('Subjects', _schedulerService.schedule.map((sc) => sc.subject.name).toSet().length.toString(), Colors.blue, Icons.book),
              _statCard('Rooms', scheduledRooms.length.toString(), Colors.green, Icons.meeting_room),
              _statCard('Sections', scheduledSections.length.toString(), Colors.orange, Icons.groups),
            ],
          ),
          const SizedBox(height: 24),
          const Text('Live Room Status', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          scheduledRooms.isEmpty 
            ? const Center(child: Padding(padding: EdgeInsets.all(20), child: Text('No rooms assigned yet.')))
            : ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: scheduledRooms.length,
                itemBuilder: (context, i) {
                  final roomName = scheduledRooms[i];
                  bool isOccupied = _schedulerService.schedule.any((sc) => sc.room.name == roomName && sc.day == DateTime.now().weekday);
                  return Card(
                    child: ListTile(
                      leading: Icon(Icons.meeting_room, color: isOccupied ? Colors.red : Colors.green),
                      title: Text(roomName),
                      subtitle: const Text('Status: Manual Entry Room'),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: isOccupied ? Colors.red[50] : Colors.green[50],
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          isOccupied ? 'Occupied' : 'Available',
                          style: TextStyle(color: isOccupied ? Colors.red : Colors.green, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }

  // --- MODULE: MANAGE SUBJECTS ---
  Widget _buildManageSubjects() {
    final scheduledSubjects = _schedulerService.schedule.map((sc) => sc.subject.name).toSet().toList();
    
    if (scheduledSubjects.isEmpty) {
      return const Center(child: Text('No subjects scheduled yet.'));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: scheduledSubjects.length,
      itemBuilder: (context, i) {
        final subName = scheduledSubjects[i];
        final subSchedules = _schedulerService.schedule.where((sc) => sc.subject.name == subName).toList();
        
        return Card(
          child: ExpansionTile(
            leading: const Icon(Icons.book, color: Colors.blue),
            title: Text(subName, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('Slots: ${subSchedules.length}'),
            children: subSchedules.map((sc) => ListTile(
              dense: true,
              title: Text('Instructor: ${sc.teacher.name} | Sec: ${sc.section.name}'),
              subtitle: Text('Room: ${sc.room.name} | ${getDayName(sc.day)}: ${formatMinutesToTime(sc.timeSlot.startHour * 60 + sc.timeSlot.startMinute)} - ${formatMinutesToTime(sc.timeSlot.endHour * 60 + sc.timeSlot.endMinute)}'),
            )).toList(),
          ),
        );
      },
    );
  }

  // --- MODULE: MANUAL ASSIGNMENT ---
  Widget _buildManualAssignment() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          const Text('Manually Assign Teacher & Schedule', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          TextFormField(
            decoration: const InputDecoration(labelText: 'Teacher Name', border: OutlineInputBorder()),
            onChanged: (v) => setState(() => _teacherName = v),
          ),
          const SizedBox(height: 12),
          TextFormField(
            decoration: const InputDecoration(labelText: 'Subject Name', border: OutlineInputBorder()),
            onChanged: (v) => setState(() => _subjectName = v),
          ),
          const SizedBox(height: 12),
          TextFormField(
            decoration: const InputDecoration(labelText: 'Room Name', border: OutlineInputBorder()),
            onChanged: (v) => setState(() => _roomName = v),
          ),
          const SizedBox(height: 12),
          TextFormField(
            decoration: const InputDecoration(labelText: 'Section Name (e.g. BSIT-3A)', border: OutlineInputBorder()),
            onChanged: (v) => setState(() => _sectionName = v),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            decoration: const InputDecoration(labelText: 'Select Day', border: OutlineInputBorder()),
            value: _dayIndex,
            items: List.generate(_dayNames.length, (index) {
              return DropdownMenuItem(value: index + 1, child: Text(_dayNames[index]));
            }),
            onChanged: (v) => setState(() => _dayIndex = v!),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  decoration: const InputDecoration(labelText: 'Start Time (e.g. 10:30 AM)', border: OutlineInputBorder()),
                  initialValue: _startTime,
                  onChanged: (v) => setState(() => _startTime = v),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextFormField(
                  decoration: const InputDecoration(labelText: 'End Time (e.g. 1:00 PM)', border: OutlineInputBorder()),
                  initialValue: _endTime,
                  onChanged: (v) => setState(() => _endTime = v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(minimumSize: const Size(double.infinity, 50)),
            onPressed: () async {
              if (_teacherName.isNotEmpty && _subjectName.isNotEmpty && _roomName.isNotEmpty && _sectionName.isNotEmpty) {
                final start = parseTimeToMinutes(_startTime);
                final end = parseTimeToMinutes(_endTime);

                final manualTeacher = Teacher(
                  id: 'M_T_${DateTime.now().millisecondsSinceEpoch}',
                  name: _teacherName,
                  expertiseSubjectIds: const [],
                  courseId: 'C1',
                  availableDays: const [1,2,3,4,5,6],
                  // Treat manual teachers as available whole day for suggestions (8AM-5PM).
                  availableTimeSlots: const [TimeSlot(startHour: 8, startMinute: 0, endHour: 17, endMinute: 0)],
                );
                
                final manualSubject = Subject(
                  id: 'M_S_${DateTime.now().millisecondsSinceEpoch}',
                  name: _subjectName,
                  units: 3,
                  requirements: const [],
                  courseId: 'C1',
                );

                final manualRoom = Room(
                  id: 'M_R_${DateTime.now().millisecondsSinceEpoch}',
                  name: _roomName,
                  capacity: 40,
                  equipment: const [],
                );

                final manualSection = Section(
                  id: 'M_SEC_${DateTime.now().millisecondsSinceEpoch}',
                  name: _sectionName,
                  courseId: 'C1',
                );
                
                final desiredSlot = TimeSlot(
                  startHour: start['hour']!,
                  startMinute: start['minute']!,
                  endHour: end['hour']!,
                  endMinute: end['minute']!,
                );
                final desiredStartMinutes = desiredSlot.startHour * 60 + desiredSlot.startMinute;
                final desiredEndMinutes = desiredSlot.endHour * 60 + desiredSlot.endMinute;
                if (desiredEndMinutes <= desiredStartMinutes) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Invalid time range. End time must be after start time.'),
                      backgroundColor: Colors.red,
                    ),
                  );
                  return;
                }

                // Pre-check conflicts and suggest alternatives.
                final conflicts = _schedulerService.findTeacherOrRoomConflicts(
                  teacher: manualTeacher,
                  room: manualRoom,
                  day: _dayIndex,
                  slot: desiredSlot,
                );
                if (conflicts.isNotEmpty) {
                  final suggestions = _schedulerService.suggestAlternativeTimeSlots(
                    teacher: manualTeacher,
                    room: manualRoom,
                    day: _dayIndex,
                    desiredSlot: desiredSlot,
                    dayStartMinutes: 8 * 60,
                    dayEndMinutes: 17 * 60,
                    stepMinutes: 30,
                    maxSuggestions: 8,
                  );

                  if (!context.mounted) return;
                  await showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Schedule conflict detected'),
                      content: SizedBox(
                        width: 420,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'The selected teacher or room already has a class during this time.',
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Conflicting schedule(s):',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            ...conflicts.take(3).map((sc) {
                              final t1 = formatMinutesToTime(sc.timeSlot.startHour * 60 + sc.timeSlot.startMinute);
                              final t2 = formatMinutesToTime(sc.timeSlot.endHour * 60 + sc.timeSlot.endMinute);
                              return Text(
                                '- ${sc.room.name} | ${sc.teacher.name} | ${getDayName(sc.day)} | $t1 – $t2',
                              );
                            }),
                            const SizedBox(height: 12),
                            Text(
                              'Suggested available time slots for ${getDayName(_dayIndex)}:',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            if (suggestions.isEmpty)
                              const Text('No alternative slots found for this day.')
                            else
                              Flexible(
                                child: ListView.separated(
                                  shrinkWrap: true,
                                  itemCount: suggestions.length,
                                  separatorBuilder: (_, __) => const Divider(height: 1),
                                  itemBuilder: (_, i) {
                                    final s = suggestions[i];
                                    final label =
                                        '${formatMinutesToTime(s.startHour * 60 + s.startMinute)} – ${formatMinutesToTime(s.endHour * 60 + s.endMinute)}';
                                    return ListTile(
                                      title: Text(label),
                                      trailing: const Icon(Icons.arrow_forward),
                                      onTap: () async {
                                        Navigator.pop(ctx, s);
                                      },
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ).then((picked) async {
                    if (picked is! TimeSlot) return;
                    final err = await _schedulerService.addManualSchedule(
                      room: manualRoom,
                      teacher: manualTeacher,
                      subject: manualSubject,
                      section: manualSection,
                      day: _dayIndex,
                      slot: picked,
                      courseId: widget.currentUser.courseId,
                    );
                    if (!mounted) return;
                    if (err != null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(err), backgroundColor: Colors.red),
                      );
                    } else {
                      setState(() {});
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Assignment Saved using suggested time!'), backgroundColor: Colors.green),
                      );
                    }
                  });
                  return;
                }

                final error = await _schedulerService.addManualSchedule(
                  room: manualRoom,
                  teacher: manualTeacher,
                  subject: manualSubject,
                  section: manualSection,
                  day: _dayIndex,
                  slot: desiredSlot,
                  courseId: widget.currentUser.courseId,
                );
                if (error != null) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error), backgroundColor: Colors.red));
                } else {
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Assignment Saved!'), backgroundColor: Colors.green));
                }
              } else {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please fill all fields.')));
              }
            },
            icon: const Icon(Icons.save),
            label: const Text('Save Assignment'),
          ),
          const Divider(height: 40),
          const Text('Existing Assignments', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 8),
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _schedulerService.schedule.length,
            itemBuilder: (context, i) {
              final sc = _schedulerService.schedule[i];
              return Card(
                child: ListTile(
                  title: Text('${sc.teacher.name} - ${sc.subject.name} (${sc.section.name})'),
                  subtitle: Text('${sc.room.name} | ${getDayName(sc.day)} | ${formatMinutesToTime(sc.timeSlot.startHour * 60 + sc.timeSlot.startMinute)} - ${formatMinutesToTime(sc.timeSlot.endHour * 60 + sc.timeSlot.endMinute)}'),
                  trailing: IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => setState(() => _schedulerService.removeSchedule(i))),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // --- MODULE: MANAGE ROOMS ---
  Widget _buildManageRooms() {
    final scheduledRoomNames = _schedulerService.schedule.map((sc) => sc.room.name).toSet().toList();
    return ListView.builder(
      itemCount: scheduledRoomNames.length,
      itemBuilder: (context, i) {
        final roomName = scheduledRoomNames[i];
        final roomSchedule = _schedulerService.schedule.where((sc) => sc.room.name == roomName).toList();
        return Card(
          child: ExpansionTile(
            leading: const Icon(Icons.meeting_room),
            title: Text(roomName),
            subtitle: Text('Total Slots: ${roomSchedule.length}'),
            children: roomSchedule.map((sc) => ListTile(
                dense: true,
                title: Text('${sc.subject.name} (${sc.section.name})'),
                subtitle: Text('Teacher: ${sc.teacher.name} | ${getDayName(sc.day)}: ${formatMinutesToTime(sc.timeSlot.startHour * 60 + sc.timeSlot.startMinute)} - ${formatMinutesToTime(sc.timeSlot.endHour * 60 + sc.timeSlot.endMinute)}'),
              )).toList(),
          ),
        );
      },
    );
  }

  // --- MODULE: MANAGE SECTIONS ---
  Widget _buildManageSections() {
    final scheduledSections = _schedulerService.schedule.map((sc) => sc.section.name).toSet().toList();

    if (scheduledSections.isEmpty) {
      return const Center(child: Text('No sections scheduled yet.'));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: scheduledSections.length,
      itemBuilder: (context, i) {
        final sectionName = scheduledSections[i];
        final sectionSchedule = _schedulerService.schedule.where((sc) => sc.section.name == sectionName).toList();
        
        return Card(
          child: ExpansionTile(
            leading: const Icon(Icons.groups, color: Colors.orange),
            title: Text(sectionName, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('Slots: ${sectionSchedule.length}'),
            children: sectionSchedule.map((sc) => ListTile(
                  dense: true,
                  title: Text(sc.subject.name),
                  subtitle: Text('Room: ${sc.room.name} | Teacher: ${sc.teacher.name}\n${getDayName(sc.day)}: ${formatMinutesToTime(sc.timeSlot.startHour * 60 + sc.timeSlot.startMinute)} - ${formatMinutesToTime(sc.timeSlot.endHour * 60 + sc.timeSlot.endMinute)}'),
                )).toList(),
          ),
        );
      },
    );
  }

  // --- MODULE: SCHEDULE MANAGEMENT ---
  Widget _buildScheduleManagement() {
    return DefaultTabController(
      length: _dayNames.length,
      child: Scaffold(
        appBar: TabBar(
          isScrollable: true,
          tabs: _dayNames.map((day) => Tab(text: day)).toList(),
          labelColor: Colors.blueGrey,
        ),
        body: TabBarView(
          children: List.generate(_dayNames.length, (index) {
            final dayInt = index + 1;
            final daySchedules = _schedulerService.schedule
                .where((sc) => sc.day == dayInt)
                .toList()
              ..sort((a, b) {
                int aMin = a.timeSlot.startHour * 60 + a.timeSlot.startMinute;
                int bMin = b.timeSlot.startHour * 60 + b.timeSlot.startMinute;
                return aMin.compareTo(bMin);
              });

            if (daySchedules.isEmpty) {
              return const Center(child: Text('No classes scheduled for this day.'));
            }

            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: daySchedules.length,
              itemBuilder: (context, i) {
                final sc = daySchedules[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Colors.blueGrey[50],
                      child: Text(sc.section.name.length > 2 ? sc.section.name.substring(sc.section.name.length - 2) : '?', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                    title: Text('${sc.subject.name} (${sc.section.name})', style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('Teacher: ${sc.teacher.name} | Room: ${sc.room.name}'),
                    trailing: Text('${formatMinutesToTime(sc.timeSlot.startHour * 60 + sc.timeSlot.startMinute)}\n${formatMinutesToTime(sc.timeSlot.endHour * 60 + sc.timeSlot.endMinute)}',
                      textAlign: TextAlign.end, style: const TextStyle(color: Colors.blueGrey, fontSize: 10)),
                  ),
                );
              },
            );
          }),
        ),
      ),
    );
  }

  // --- MODULE: ROOM AVAILABILITY ---
  Widget _buildRoomAvailability() {
    final scheduledRoomNames = _schedulerService.schedule.map((sc) => sc.room.name).toSet().toList();
    
    if (scheduledRoomNames.isEmpty) {
      return const Center(child: Text('Add assignments to see room availability.'));
    }

    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: scheduledRoomNames.length,
      itemBuilder: (context, i) {
        final roomName = scheduledRoomNames[i];
        
        return Card(
          margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.blueGrey[50],
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                ),
                child: Text(roomName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: List.generate(_dayNames.length, (dayIndex) {
                      final dayInt = dayIndex + 1;
                      final isOccupied = _schedulerService.schedule.any(
                        (sc) => sc.room.name == roomName && sc.day == dayInt
                      );
                      
                      return Container(
                        width: 85,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                        decoration: BoxDecoration(
                          color: isOccupied ? Colors.red[50] : Colors.green[50],
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: isOccupied ? Colors.red[200]! : Colors.green[200]!),
                        ),
                        child: Column(
                          children: [
                            Text(_dayNames[dayIndex].substring(0, 3), 
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: isOccupied ? Colors.red[900] : Colors.green[900])),
                            const SizedBox(height: 4),
                            Icon(isOccupied ? Icons.cancel : Icons.check_circle, 
                              size: 16, color: isOccupied ? Colors.red : Colors.green),
                            const SizedBox(height: 2),
                            Text(isOccupied ? 'Occupied' : 'Free', 
                              style: TextStyle(fontSize: 10, color: isOccupied ? Colors.red[700] : Colors.green[700])),
                          ],
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // --- MODULE: REPORTS ---
  Widget _buildReports() {
    final scheduledRoomNames = _schedulerService.schedule.map((sc) => sc.room.name).toSet().toList();
    final scheduledTeacherNames = _schedulerService.schedule.map((sc) => sc.teacher.name).toSet().toList();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: const TabBar(
          tabs: [
            Tab(text: 'Room Utilization'),
            Tab(text: 'Teacher Load'),
          ],
        ),
        body: TabBarView(
          children: [
            ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: scheduledRoomNames.length,
              itemBuilder: (context, i) {
                final report = _schedulerService.getRoomUtilizationReport(scheduledRoomNames[i]);
                return Card(
                  child: ListTile(
                    title: Text(report['roomName']),
                    subtitle: LinearProgressIndicator(value: report['utility'] / 100),
                    trailing: Text('${report['utility'].toStringAsFixed(1)}% Usage'),
                  ),
                );
              },
            ),
            ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: scheduledTeacherNames.length,
              itemBuilder: (context, i) {
                final report = _schedulerService.getTeacherLoadReport(scheduledTeacherNames[i]);
                return Card(
                  child: ListTile(
                    title: Text(report['teacher']),
                    subtitle: Text('Total Assigned: ${report['totalUnits']} Units'),
                    trailing: const Icon(Icons.person),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // --- MODULE: SETTINGS ---
  Widget _buildSettings() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('System Configuration', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.school),
                title: const Text('Institution Name'),
                subtitle: Text(_institutionName),
                trailing: const Icon(Icons.edit),
                onTap: () => _showEditSettingDialog('Institution Name', _institutionName, (v) => setState(() => _institutionName = v)),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.dark_mode),
                title: const Text('Dark Mode'),
                value: _darkMode,
                onChanged: (v) => setState(() => _darkMode = v),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.notifications),
                title: const Text('Conflict Notifications'),
                value: _notificationsEnabled,
                onChanged: (v) => setState(() => _notificationsEnabled = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const Text('Database Management', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: const Icon(Icons.delete_forever, color: Colors.red),
            title: const Text('Clear All Schedule Data', style: TextStyle(color: Colors.red)),
            subtitle: const Text('Permanently delete all manual assignments'),
            onTap: () {
              setState(() => _schedulerService.clearSchedule());
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('All data cleared.')));
            },
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: const Icon(Icons.backup),
            title: const Text('Export CSV Backup'),
            onTap: () {
              final csv = _schedulerService.generateCsvExport();
              showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('CSV Export Ready'),
                  content: SingleChildScrollView(child: Text(csv)),
                  actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _showEditSettingDialog(String title, String currentVal, Function(String) onSave) {
    final controller = TextEditingController(text: currentVal);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Edit $title'),
        content: TextField(controller: controller, decoration: InputDecoration(labelText: title)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(onPressed: () {
            onSave(controller.text);
            Navigator.pop(ctx);
          }, child: const Text('Save')),
        ],
      ),
    );
  }

  Widget _statCard(String label, String val, Color col, IconData icon) {
    return Expanded(
      child: Card(
        color: col.withOpacity(0.05),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            children: [
              Icon(icon, color: col),
              const SizedBox(height: 4),
              Text(val, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              Text(label, style: const TextStyle(fontSize: 10)),
            ],
          ),
        ),
      ),
    );
  }
}
