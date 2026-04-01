enum RoomEquipment { projector, lab, ac, whiteboard }

class Room {
  final String id;
  final String name;
  final int capacity;
  final List<RoomEquipment> equipment;

  Room({
    required this.id,
    required this.name,
    required this.capacity,
    required this.equipment,
  });
}
