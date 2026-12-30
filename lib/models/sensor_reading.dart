/// Model representing a live sensor reading from Firebase.
/// Firebase path: /sensor_readings/latest
class SensorReading {
  final double mq135;
  final double tgs822;
  final double mq7;
  final String timestamp;

  const SensorReading({
    required this.mq135,
    required this.tgs822,
    required this.mq7,
    required this.timestamp,
  });

  factory SensorReading.fromMap(Map<dynamic, dynamic> map) {
    return SensorReading(
      mq135: (map['mq135'] ?? 0.0).toDouble(),
      tgs822: (map['tgs822'] ?? 0.0).toDouble(),
      mq7: (map['mq7'] ?? 0.0).toDouble(),
      timestamp: map['timestamp']?.toString() ?? '',
    );
  }

  @override
  String toString() =>
      'SensorReading(mq135: $mq135, tgs822: $tgs822, mq7: $mq7, ts: $timestamp)';
}
