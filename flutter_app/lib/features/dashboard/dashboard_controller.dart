import 'dart:async';
import 'package:flutter/foundation.dart';

import '../../data/home_repository.dart';
import '../../domain/home_models.dart';

class DashboardController extends ChangeNotifier {
  DashboardController(this.repository) : _snapshot = repository.current {
    _subscription = repository.changes.listen((snapshot) {
      if (_disposed) return;
      _snapshot = snapshot;
      notifyListeners();
    }, onError: (Object error) {
      if (_disposed) return;
      _error = 'Workspace updates unavailable: $error';
      notifyListeners();
    });
  }

  final HomeRepository repository;
  late final StreamSubscription<HomeSnapshot> _subscription;
  HomeSnapshot _snapshot;
  String _query = '';
  String? _error;
  DeviceFilter _filter = DeviceFilter.all;
  bool _busy = false, _disposed = false;
  HomeSnapshot get snapshot => _snapshot;
  String get query => _query;
  DeviceFilter get filter => _filter;
  String? get error => _error;
  bool get busy => _busy;

  List<HomeDevice> get visibleDevices => snapshot.devices.where((device) {
        final text = '${device.name} ${device.ip} ${device.mac}'.toLowerCase();
        final matches = _filter == DeviceFilter.all || device.approved == (_filter == DeviceFilter.approved);
        return matches && text.contains(_query.toLowerCase().trim());
      }).toList();

  void search(String value) { _query = value; notifyListeners(); }
  void changeFilter(DeviceFilter value) { _filter = value; notifyListeners(); }
  void dismissError() { _error = null; notifyListeners(); }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy || _disposed) return;
    _busy = true; _error = null; notifyListeners();
    try { await action(); }
    catch (error) { _error = error.toString(); }
    finally { if (!_disposed) { _busy = false; notifyListeners(); } }
  }

  Future<void> toggleLight(int index) => _perform(() => repository.setLight(index, !snapshot.lights[index]));
  Future<void> setMode(HomeMode mode) => _perform(() => repository.setMode(mode));
  Future<void> approve(HomeDevice device) => _perform(() => repository.setApproved(device.id, !device.approved));
  Future<void> scan() => _perform(repository.refreshSampleScan);
  Future<void> motion() => _perform(repository.simulateMotion);

  @override
  void dispose() { _disposed = true; _subscription.cancel(); super.dispose(); }
}
