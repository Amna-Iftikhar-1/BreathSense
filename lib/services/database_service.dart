import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import '../models/sensor_reading.dart';
import '../models/prediction_result.dart';

/// Service for reading sensor data and prediction results from Firebase
/// Realtime Database, and writing test control commands.
///
/// Paths used:
///   Sensor readings   → /sensor_readings/latest
///   Latest result     → /users/{uid}/latest
///   History           → /users/{uid}/history
///   Test control      → /test_control
class DatabaseService {
  final FirebaseDatabase _db = FirebaseDatabase.instance;

  String get _uid => FirebaseAuth.instance.currentUser!.uid;

  // ─── Real-time streams ────────────────────────────────────────────────────

  /// Live stream of the latest sensor reading (shared device path).
  Stream<SensorReading?> get sensorReadingStream {
    return _db.ref('/sensor_readings/latest').onValue.map((event) {
      final data = event.snapshot.value;
      if (data == null) return null;
      try {
        return SensorReading.fromMap(data as Map<dynamic, dynamic>);
      } catch (_) {
        return null;
      }
    });
  }

  /// Live stream of THIS user's latest AI prediction result.
  Stream<PredictionResult?> get userLatestStream {
    return _db.ref('/users/$_uid/latest').onValue.map((event) {
      final data = event.snapshot.value;
      if (data == null) return null;
      try {
        return PredictionResult.fromMap(data as Map<dynamic, dynamic>);
      } catch (_) {
        return null;
      }
    });
  }

  /// Live stream of /test_control/status.
  Stream<String> get testControlStatusStream {
    return _db.ref('/test_control/status').onValue.map((event) {
      return event.snapshot.value?.toString() ?? 'idle';
    });
  }

  /// Live stream of THIS user's full history, newest first.
  Stream<List<PredictionResult>> get userHistoryStream {
    return _db.ref('/users/$_uid/history').onValue.map((event) {
      if (!event.snapshot.exists || event.snapshot.value == null) return [];
      try {
        final data = event.snapshot.value as Map<dynamic, dynamic>;
        final results = data.values
            .map((v) => PredictionResult.fromMap(v as Map<dynamic, dynamic>))
            .toList();
        results.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        return results;
      } catch (_) {
        return [];
      }
    });
  }

  // ─── One-shot fetch ───────────────────────────────────────────────────────

  /// Fetches THIS user's history list once. Used for pull-to-refresh.
  Future<List<PredictionResult>> fetchUserHistory() async {
    try {
      final snapshot = await _db.ref('/users/$_uid/history').get();
      if (!snapshot.exists || snapshot.value == null) return [];
      final data = snapshot.value as Map<dynamic, dynamic>;
      final results = data.values
          .map((v) => PredictionResult.fromMap(v as Map<dynamic, dynamic>))
          .toList();
      results.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return results;
    } catch (_) {
      return [];
    }
  }

  // ─── Test control writes ──────────────────────────────────────────────────

  /// Writes a START command to /test_control.
  ///
  /// [volunteer] switches the test to data-collection mode: the ESP32 saves
  /// the sample and finishes the test itself (no backend needed), and the
  /// volunteer's details are stored next to the sample in
  /// /collection/{testId}/meta. Only an anonymous ID is stored — no names.
  Future<void> startTest({
    required String testId,
    Map<String, dynamic>? volunteer,
  }) async {
    final collect = volunteer != null;
    if (collect) {
      await _db.ref('/collection/$testId/meta').set({
        ...volunteer,
        'uid': _uid,
        'created': DateTime.now().toUtc().toIso8601String(),
      });
    }
    await _db.ref('/test_control').set({
      'command': 'start',
      'status': 'calibrating',
      'test_id': testId,
      'uid': _uid,
      'mode': collect ? 'collect' : 'live',
    });
  }

  /// Writes a RESET command to /test_control.
  Future<void> resetTest() async {
    await _db.ref('/test_control').set({
      'command': 'reset',
      'status': 'idle',
    });
  }
}
