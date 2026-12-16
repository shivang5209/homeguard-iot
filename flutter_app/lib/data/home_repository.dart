import '../domain/home_models.dart';

/// The UI consumes snapshots rather than Firebase or USB APIs directly.
/// A real repository must publish acknowledged hardware state, never assume a
/// queued command executed. It must enforce authorization in its backend.
abstract class HomeRepository {
  HomeSnapshot get current;
  Stream<HomeSnapshot> get changes;
  Future<void> setLight(int index, bool on);
  Future<void> setMode(HomeMode mode);
  Future<void> setApproved(String deviceId, bool approved);
  Future<void> refreshSampleScan();
  Future<void> simulateMotion();
  void dispose();
}
