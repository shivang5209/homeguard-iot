enum HomeMode { manual, automatic, armed }
enum DeviceFilter { all, approved, unknown }
enum EventLevel { info, success, warning, danger }

extension HomeModeLabel on HomeMode {
  String get label => switch (this) {
        HomeMode.manual => 'Manual',
        HomeMode.automatic => 'Auto',
        HomeMode.armed => 'Armed',
      };
  String get description => switch (this) {
        HomeMode.manual => 'You’re in control',
        HomeMode.automatic => 'Motion controls lighting',
        HomeMode.armed => 'Motion raises an alert',
      };
}

class HomeDevice {
  const HomeDevice({required this.id, required this.name, required this.kind, required this.ip, required this.mac, required this.approved, required this.lastSeen});
  final String id, name, kind, ip, mac;
  final bool approved;
  final DateTime lastSeen;

  HomeDevice copyWith({bool? approved, DateTime? lastSeen}) => HomeDevice(
        id: id, name: name, kind: kind, ip: ip, mac: mac,
        approved: approved ?? this.approved,
        lastSeen: lastSeen ?? this.lastSeen,
      );
}

class HomeEvent {
  const HomeEvent({required this.id, required this.title, required this.detail, required this.level, required this.at});
  final String id, title, detail;
  final EventLevel level;
  final DateTime at;
}

class HomeSnapshot {
  HomeSnapshot({
    required this.mode,
    required this.motion,
    required List<bool> lights,
    required List<HomeDevice> devices,
    required List<HomeEvent> events,
    required this.simulator,
    required this.connectionLabel,
    this.lastScan,
  }) : lights = List.unmodifiable(lights), devices = List.unmodifiable(devices), events = List.unmodifiable(events);

  final HomeMode mode;
  final bool motion, simulator;
  final List<bool> lights;
  final List<HomeDevice> devices;
  final List<HomeEvent> events;
  final DateTime? lastScan;
  final String connectionLabel;
  int get approvedCount => devices.where((device) => device.approved).length;
  int get unknownCount => devices.length - approvedCount;
  int get lightsOn => lights.where((light) => light).length;

  HomeSnapshot copyWith({HomeMode? mode, bool? motion, List<bool>? lights, List<HomeDevice>? devices, List<HomeEvent>? events, DateTime? lastScan}) => HomeSnapshot(
        mode: mode ?? this.mode, motion: motion ?? this.motion,
        lights: lights ?? this.lights, devices: devices ?? this.devices,
        events: events ?? this.events, lastScan: lastScan ?? this.lastScan,
        simulator: simulator, connectionLabel: connectionLabel,
      );
}

String relativeTime(DateTime time) {
  final duration = DateTime.now().difference(time);
  if (duration.inSeconds < 60) return 'Just now';
  if (duration.inMinutes < 60) return '${duration.inMinutes}m ago';
  if (duration.inHours < 24) return '${duration.inHours}h ago';
  return '${duration.inDays}d ago';
}
