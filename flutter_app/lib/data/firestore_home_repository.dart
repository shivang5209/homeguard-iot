import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/home_models.dart';
import 'home_repository.dart';

/// Live Cloud Firestore repository for an authorized home.
/// Hardware state and device telemetry are published by the Windows laptop agent;
/// client actions queue commands and update device approval metadata.
class FirestoreHomeRepository implements HomeRepository {
  FirestoreHomeRepository({
    required this.homeId,
    required this.userId,
    this.userEmail,
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance {
    _current = HomeSnapshot(
      mode: HomeMode.manual,
      motion: false,
      lights: const [false, false],
      devices: const [],
      events: const [],
      simulator: false,
      connectionLabel: 'Connecting to Firestore…',
    );
    _subscribe();
  }

  final String homeId;
  final String userId;
  final String? userEmail;
  final FirebaseFirestore _firestore;
  final _updates = StreamController<HomeSnapshot>.broadcast();

  late HomeSnapshot _current;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _stateSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _devicesSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _eventsSub;

  DocumentReference<Map<String, dynamic>> get _homeRef => _firestore.collection('homes').doc(homeId);

  @override
  HomeSnapshot get current => _current;

  @override
  Stream<HomeSnapshot> get changes => _updates.stream;

  void _subscribe() {
    _stateSub = _homeRef.collection('state').doc('current').snapshots().listen(
      (doc) {
        final data = doc.data();
        if (data == null) {
          _emit(
            HomeSnapshot(
              mode: _current.mode,
              motion: _current.motion,
              lights: _current.lights,
              devices: _current.devices,
              events: _current.events,
              simulator: false,
              connectionLabel: 'Firestore connected · awaiting laptop agent',
              lastScan: _current.lastScan,
            ),
          );
          return;
        }
        final rawLights = (data['lights'] as List<dynamic>?)
            ?.map((item) => item == true)
            .toList(growable: false);
        final lights = rawLights != null && rawLights.length >= 2
            ? rawLights.take(2).toList(growable: false)
            : const [false, false];
        _emit(
          HomeSnapshot(
            mode: _parseMode(data['mode'] as String?),
            motion: data['motion'] == true,
            lights: lights,
            devices: _current.devices,
            events: _current.events,
            simulator: data['simulator'] == true,
            connectionLabel: (data['connectionLabel'] as String?)?.trim().isNotEmpty == true
                ? (data['connectionLabel'] as String).trim()
                : 'Firestore live ($homeId)',
            lastScan: _parseTimestamp(data['lastScan']),
          ),
        );
      },
      onError: _forwardError,
    );

    _devicesSub = _homeRef.collection('devices').snapshots().listen(
      (snapshot) {
        final devices = snapshot.docs.map(_deviceFromDoc).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _emit(_current.copyWith(devices: devices));
      },
      onError: _forwardError,
    );

    _eventsSub = _homeRef
        .collection('events')
        .orderBy('at', descending: true)
        .limit(100)
        .snapshots()
        .listen(
      (snapshot) {
        final events = snapshot.docs.map(_eventFromDoc).toList();
        _emit(_current.copyWith(events: events));
      },
      onError: _forwardError,
    );
  }

  void _emit(HomeSnapshot next) {
    _current = next;
    if (!_updates.isClosed) {
      _updates.add(next);
    }
  }

  void _forwardError(Object error) {
    if (!_updates.isClosed) {
      _updates.addError(error);
    }
  }

  static HomeMode _parseMode(String? value) => switch (value) {
        'automatic' => HomeMode.automatic,
        'armed' => HomeMode.armed,
        _ => HomeMode.manual,
      };

  static EventLevel _parseLevel(String? value) => switch (value) {
        'success' => EventLevel.success,
        'warning' => EventLevel.warning,
        'danger' => EventLevel.danger,
        _ => EventLevel.info,
      };

  static DateTime _parseTimestamp(Object? value, {DateTime? fallback}) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value) ?? fallback ?? DateTime.now();
    return fallback ?? DateTime.now();
  }

  HomeDevice _deviceFromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    return HomeDevice(
      id: doc.id,
      name: (data['name'] as String?)?.trim().isNotEmpty == true
          ? (data['name'] as String).trim()
          : doc.id,
      kind: (data['kind'] as String?)?.trim().isNotEmpty == true
          ? (data['kind'] as String).trim()
          : 'Unidentified',
      ip: (data['ip'] as String?) ?? '—',
      mac: (data['mac'] as String?) ?? '—',
      approved: data['approved'] == true,
      lastSeen: _parseTimestamp(data['lastSeen']),
    );
  }

  HomeEvent _eventFromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    return HomeEvent(
      id: doc.id,
      title: (data['title'] as String?) ?? 'Home event',
      detail: (data['detail'] as String?) ?? '',
      level: _parseLevel(data['level'] as String?),
      at: _parseTimestamp(data['at']),
    );
  }

  Future<void> _queueCommand(Map<String, dynamic> payload) async {
    await _homeRef.collection('commands').add({
      ...payload,
      'createdBy': userId,
      if (userEmail != null) 'createdByEmail': userEmail,
      'createdAt': FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(DateTime.now().add(const Duration(seconds: 30))),
      'status': 'pending',
    });
  }

  Future<void> _logEvent(String title, String detail, EventLevel level) async {
    await _homeRef.collection('events').add({
      'title': title,
      'detail': detail,
      'level': level.name,
      'actorUid': userId,
      'at': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> setLight(int index, bool on) async {
    if (index < 0 || index >= current.lights.length) throw ArgumentError('Unknown light');
    if (current.mode != HomeMode.manual) throw StateError('Select Manual mode first.');
    await _queueCommand({'type': 'set_light', 'lightIndex': index, 'on': on});
    await _logEvent(
      'Light command queued',
      'Requested ${index == 0 ? 'Living room' : 'Bedroom'} light ${on ? 'on' : 'off'}. Awaiting laptop agent / ESP32 acknowledgement.',
      EventLevel.info,
    );
  }

  @override
  Future<void> setMode(HomeMode mode) async {
    await _queueCommand({'type': 'set_mode', 'mode': mode.name});
    await _logEvent(
      'Mode command queued',
      'Requested ${mode.label} mode. Awaiting laptop agent / ESP32 acknowledgement.',
      EventLevel.info,
    );
  }

  @override
  Future<void> setApproved(String deviceId, bool approved) async {
    final match = current.devices.where((device) => device.id == deviceId).toList();
    if (match.isEmpty) throw ArgumentError('Unknown device');
    await _homeRef.collection('devices').doc(deviceId).update({
      'approved': approved,
      'updatedBy': userId,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _logEvent(
      'Device approval updated',
      '${match.first.name} marked ${approved ? 'approved' : 'unknown'}. Router access is unchanged.',
      approved ? EventLevel.success : EventLevel.warning,
    );
  }

  @override
  Future<void> refreshSampleScan() async {
    await _queueCommand({'type': 'scan_lan'});
    await _logEvent(
      'LAN scan requested',
      'Queued scan request for the Windows laptop agent. Cloud UI cannot scan the LAN directly.',
      EventLevel.info,
    );
  }

  @override
  Future<void> simulateMotion() async {
    throw StateError('PIR motion simulation is only available in Demo mode.');
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _devicesSub?.cancel();
    _eventsSub?.cancel();
    _updates.close();
  }
}
