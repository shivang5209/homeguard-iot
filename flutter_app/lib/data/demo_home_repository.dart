import 'dart:async';

import '../domain/home_models.dart';
import 'home_repository.dart';

/// In-memory demonstration only. Does not scan networks, persist data, sign in,
/// enforce firewall rules, or communicate with physical devices.
class DemoHomeRepository implements HomeRepository {
  DemoHomeRepository() {
    final now = DateTime.now();
    _current = HomeSnapshot(
      mode: HomeMode.manual, motion: false, lights: [false, false],
      simulator: true, connectionLabel: 'Local simulator',
      devices: [
        HomeDevice(id: 'esp32-demo', name: 'Living room ESP32', kind: 'Microcontroller', ip: '192.168.1.42', mac: '02:00:00:00:00:42', approved: true, lastSeen: now),
        HomeDevice(id: 'laptop-demo', name: 'Home laptop', kind: 'Computer', ip: '192.168.1.10', mac: '02:00:00:00:00:10', approved: true, lastSeen: now),
        HomeDevice(id: 'phone-demo', name: 'Personal phone', kind: 'Mobile device', ip: '192.168.1.18', mac: '02:00:00:00:00:18', approved: true, lastSeen: now),
        HomeDevice(id: 'unknown-demo', name: 'Unrecognized device', kind: 'Unidentified', ip: '192.168.1.67', mac: '02:00:00:00:00:67', approved: false, lastSeen: now),
      ],
      events: [HomeEvent(id: 'ready', title: 'Demo workspace ready', detail: 'Sample inventory and simulated LEDs/PIR. No real network scan.', level: EventLevel.info, at: now)],
    );
  }

  final _updates = StreamController<HomeSnapshot>.broadcast();
  late HomeSnapshot _current;
  int _eventSequence = 0;
  @override
  HomeSnapshot get current => _current;
  @override
  Stream<HomeSnapshot> get changes => _updates.stream;

  void _publish(HomeSnapshot value, String title, String detail, EventLevel level) {
    final now = DateTime.now();
    final event = HomeEvent(id: '${now.microsecondsSinceEpoch}-${_eventSequence++}', title: title, detail: detail, level: level, at: now);
    _current = value.copyWith(events: [event, ...value.events].take(100).toList());
    _updates.add(_current);
  }

  @override
  Future<void> setLight(int index, bool on) async {
    if (index < 0 || index >= current.lights.length) throw ArgumentError('Unknown light');
    if (current.mode != HomeMode.manual) throw StateError('Select Manual mode first.');
    final lights = [...current.lights];
    lights[index] = on;
    _publish(current.copyWith(lights: lights), 'Simulated light changed', '${index == 0 ? 'Living room' : 'Bedroom'} turned ${on ? 'on' : 'off'} in the simulator.', EventLevel.success);
  }

  @override
  Future<void> setMode(HomeMode mode) async => _publish(
        current.copyWith(mode: mode, lights: [false, false], motion: false),
        'Home mode changed', '${mode.label} mode enabled. Simulated lights reset to off.', EventLevel.info,
      );

  @override
  Future<void> setApproved(String deviceId, bool approved) async {
    if (!current.devices.any((device) => device.id == deviceId)) throw ArgumentError('Unknown device');
    final devices = current.devices.map((device) => device.id == deviceId ? device.copyWith(approved: approved) : device).toList();
    final name = devices.firstWhere((device) => device.id == deviceId).name;
    _publish(current.copyWith(devices: devices), 'Device approval updated', '$name marked ${approved ? 'approved' : 'unknown'}. Router access is unchanged.', approved ? EventLevel.success : EventLevel.warning);
  }

  @override
  Future<void> refreshSampleScan() async {
    final now = DateTime.now();
    _publish(current.copyWith(lastScan: now, devices: current.devices.map((device) => device.copyWith(lastSeen: now)).toList()), 'Sample inventory refreshed', '${current.devices.length} sample devices; ${current.unknownCount} unapproved. No LAN scan was performed.', current.unknownCount > 0 ? EventLevel.warning : EventLevel.success);
  }

  @override
  Future<void> simulateMotion() async {
    final motion = !current.motion;
    final alarm = current.mode == HomeMode.armed && motion;
    _publish(current.copyWith(motion: motion, lights: current.mode == HomeMode.automatic ? [motion, motion] : current.lights), alarm ? 'Motion while armed' : 'Simulated motion changed', motion ? 'PIR simulator: movement detected.' : 'PIR simulator: motion cleared.', alarm ? EventLevel.danger : EventLevel.info);
  }

  @override
  void dispose() { _updates.close(); }
}
