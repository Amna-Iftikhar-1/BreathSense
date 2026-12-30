/// Model representing an AI prediction result from Firebase.
/// Firebase paths:
///   Latest  → /users/{uid}/latest
///   History → /users/{uid}/history/{key}
class PredictionResult {
  final String result;
  final double confidence;
  final String timestamp;

  /// The testId this result belongs to.  May be absent in older records.
  final String? testId;

  // Optional sensor values stored alongside history entries
  final double? mq135;
  final double? tgs822;
  final double? mq7;

  const PredictionResult({
    required this.result,
    required this.confidence,
    required this.timestamp,
    this.testId,
    this.mq135,
    this.tgs822,
    this.mq7,
  });

  /// True for a real classification (Diabetic / Non-Diabetic). False for
  /// backend messages such as "Recorded" or "No breath detected".
  bool get isClassification => result.toLowerCase().contains('diabetic');

  /// Returns true when the result string indicates Diabetic (not Non-Diabetic).
  bool get isDiabetic =>
      result.toLowerCase().contains('diabetic') &&
      !result.toLowerCase().contains('non');

  factory PredictionResult.fromMap(Map<dynamic, dynamic> map) {
    return PredictionResult(
      result: map['result']?.toString() ?? 'Unknown',
      confidence: (map['confidence'] ?? 0.0).toDouble(),
      timestamp: map['timestamp']?.toString() ?? '',
      testId: map['test_id']?.toString(),
      mq135: map['mq135'] != null ? (map['mq135']).toDouble() : null,
      tgs822: map['tgs822'] != null ? (map['tgs822']).toDouble() : null,
      mq7: map['mq7'] != null ? (map['mq7']).toDouble() : null,
    );
  }

  @override
  String toString() =>
      'PredictionResult(result: $result, confidence: $confidence, ts: $timestamp, testId: $testId)';
}
