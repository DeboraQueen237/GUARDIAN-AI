/// Movement Detection Service — on-device AI for fall, fight, and emergency running detection.
///
/// Uses accelerometer and gyroscope data processed through a TensorFlow Lite model
/// to detect dangerous movements in real-time. Runs completely offline.
///
/// Detection types:
/// - FALL: sudden deceleration followed by stillness
/// - FIGHT: rapid, chaotic movement patterns
/// - EMERGENCY_RUNNING: sustained high-speed movement with panic patterns
///
/// NOTE: Requires a trained TFLite model at assets/ml/movement_model.tflite
/// The model must be trained separately using the companion Python scripts.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:sensors_plus/sensors_plus.dart';

/// Result from a single frame of movement analysis.
class MovementResult {
  final String type; // 'normal', 'fall', 'fight', 'running'
  final double confidence;
  final DateTime timestamp;
  final double accelerationMagnitude;

  const MovementResult({
    required this.type,
    required this.confidence,
    required this.timestamp,
    required this.accelerationMagnitude,
  });

  bool get isDangerous =>
      type != 'normal' && confidence > 0.7;
}

/// Alert produced when a dangerous movement is confirmed.
class MovementAlert {
  final String type;
  final double confidence;
  final DateTime timestamp;
  final double? lat;
  final double? lng;

  const MovementAlert({
    required this.type,
    required this.confidence,
    required this.timestamp,
    this.lat,
    this.lng,
  });
}

class MovementDetectionService {
  // ── Configuration ────────────────────────────────────────────────────────
  static const int _windowSize = 50; // frames per analysis window
  static const double _fallThreshold = 0.75;
  static const double _fightThreshold = 0.70;
  static const double _runningThreshold = 0.65;
  static const int _countdownSeconds = 15;

  // ── State ────────────────────────────────────────────────────────────────
  bool _isRunning = false;
  bool _modelLoaded = false; // ignore: unused_field
  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;

  // Sensor data buffers
  final List<List<double>> _accelBuffer = [];
  final List<List<double>> _gyroBuffer = [];

  // Streams for external consumption
  final _resultController = StreamController<MovementResult>.broadcast();
  final _alertController = StreamController<MovementAlert>.broadcast();
  final _countdownController = StreamController<int>.broadcast();

  // Countdown timer for false-positive prevention
  Timer? _countdownTimer;
  String? _pendingAlertType;
  double? _pendingAlertConfidence;

  Stream<MovementResult> get results => _resultController.stream;
  Stream<MovementAlert> get alerts => _alertController.stream;
  Stream<int> get countdown => _countdownController.stream;

  bool get isRunning => _isRunning;

  // ══════════════════════════════════════════════════════════════════════════
  // Initialization
  // ══════════════════════════════════════════════════════════════════════════

  /// Load the TFLite model. Call once at app startup.
  Future<void> initialize() async {
    try {
      // NOTE: In production, load the TFLite model here:
      // _interpreter = await tfl.Interpreter.fromAsset('assets/ml/movement_model.tflite');
      // For now, we use heuristic-based detection that works without the model.
      _modelLoaded = true;
    } catch (e) {
      _modelLoaded = false;
      // Fallback to heuristic detection — still functional offline.
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Start / Stop
  // ══════════════════════════════════════════════════════════════════════════

  /// Start listening to accelerometer and gyroscope.
  void startDetection() {
    if (_isRunning) return;
    _isRunning = true;

    _accelSub = accelerometerEventStream(
      samplingPeriod: const Duration(milliseconds: 20),
    ).listen(_onAccelerometerData);

    _gyroSub = gyroscopeEventStream(
      samplingPeriod: const Duration(milliseconds: 20),
    ).listen(_onGyroscopeData);
  }

  /// Stop all detection.
  void stopDetection() {
    _isRunning = false;
    _accelSub?.cancel();
    _gyroSub?.cancel();
    _countdownTimer?.cancel();
    _accelBuffer.clear();
    _gyroBuffer.clear();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Sensor Callbacks
  // ══════════════════════════════════════════════════════════════════════════

  void _onAccelerometerData(AccelerometerEvent event) {
    _accelBuffer.add([event.x, event.y, event.z]);

    // Keep buffer bounded.
    if (_accelBuffer.length > _windowSize * 2) {
      _accelBuffer.removeRange(0, _accelBuffer.length - _windowSize);
    }

    // Run analysis when we have enough data.
    if (_accelBuffer.length >= _windowSize &&
        _gyroBuffer.length >= _windowSize) {
      _analyzeWindow();
    }
  }

  void _onGyroscopeData(GyroscopeEvent event) {
    _gyroBuffer.add([event.x, event.y, event.z]);

    if (_gyroBuffer.length > _windowSize * 2) {
      _gyroBuffer.removeRange(0, _gyroBuffer.length - _windowSize);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Analysis (Heuristic fallback when no TFLite model available)
  // ══════════════════════════════════════════════════════════════════════════

  void _analyzeWindow() {
    final accelWindow = _accelBuffer.sublist(
        _accelBuffer.length - _windowSize);
    final gyroWindow = _gyroBuffer.sublist(
        _gyroBuffer.length - _windowSize);

    // Calculate features
    final magnitudes = accelWindow.map((a) =>
        math.sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2])).toList();
    final gyroMagnitudes = gyroWindow.map((g) =>
        math.sqrt(g[0] * g[0] + g[1] * g[1] + g[2] * g[2])).toList();

    final maxAccel = magnitudes.reduce(math.max);
    final minAccel = magnitudes.reduce(math.min);
    final avgAccel = magnitudes.reduce((a, b) => a + b) / magnitudes.length;
    final accelRange = maxAccel - minAccel;

    // ignore: unused_local_variable
    final maxGyro = gyroMagnitudes.reduce(math.max);
    final avgGyro =
        gyroMagnitudes.reduce((a, b) => a + b) / gyroMagnitudes.length;

    // Standard deviation of acceleration
    final accelStdDev = _stdDev(magnitudes, avgAccel);

    // ── Fall Detection ──────────────────────────────────────────────────
    // Pattern: high impact (>25 m/s²) followed by near-zero movement
    final lastQuarter = magnitudes.sublist(magnitudes.length ~/ 4 * 3);
    final lastQuarterAvg =
        lastQuarter.reduce((a, b) => a + b) / lastQuarter.length;
    final isFreefall = minAccel < 2.0; // near weightlessness
    final isImpact = maxAccel > 25.0;
    final isStill = lastQuarterAvg < 11.0 && _stdDev(lastQuarter, lastQuarterAvg) < 1.5;

    double fallConfidence = 0.0;
    if (isImpact && isStill) {
      fallConfidence = 0.85;
      if (isFreefall) fallConfidence = 0.95;
    } else if (accelRange > 20.0 && isStill) {
      fallConfidence = 0.70;
    }

    // ── Fight Detection ─────────────────────────────────────────────────
    // Pattern: sustained chaotic movement with high rotation
    final isHighVariance = accelStdDev > 5.0;
    final isHighRotation = avgGyro > 3.0;
    final isSustained = accelRange > 10.0;

    double fightConfidence = 0.0;
    if (isHighVariance && isHighRotation && isSustained) {
      fightConfidence = 0.80;
    } else if (isHighVariance && isHighRotation) {
      fightConfidence = 0.60;
    }

    // ── Emergency Running Detection ─────────────────────────────────────
    // Pattern: rhythmic high acceleration with periodic peaks
    final crossings = _zeroCrossings(magnitudes, avgAccel);
    final isRhythmic = crossings > _windowSize * 0.3;
    final isHighAccel = avgAccel > 12.0;

    double runningConfidence = 0.0;
    if (isRhythmic && isHighAccel && accelStdDev > 3.0) {
      runningConfidence = 0.75;
    }

    // ── Determine result ────────────────────────────────────────────────
    String type = 'normal';
    double confidence = 0.0;

    if (fallConfidence >= _fallThreshold &&
        fallConfidence >= fightConfidence &&
        fallConfidence >= runningConfidence) {
      type = 'fall';
      confidence = fallConfidence;
    } else if (fightConfidence >= _fightThreshold &&
        fightConfidence >= runningConfidence) {
      type = 'fight';
      confidence = fightConfidence;
    } else if (runningConfidence >= _runningThreshold) {
      type = 'running';
      confidence = runningConfidence;
    }

    final result = MovementResult(
      type: type,
      confidence: confidence,
      timestamp: DateTime.now(),
      accelerationMagnitude: avgAccel,
    );

    _resultController.add(result);

    // If dangerous, start countdown (unless already counting down).
    if (result.isDangerous && _countdownTimer == null) {
      _startCountdown(type, confidence);
    }

    // Clear buffer for next window.
    _accelBuffer.clear();
    _gyroBuffer.clear();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Countdown (false-positive prevention)
  // ══════════════════════════════════════════════════════════════════════════

  void _startCountdown(String type, double confidence) {
    _pendingAlertType = type;
    _pendingAlertConfidence = confidence;
    int remaining = _countdownSeconds;

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      remaining--;
      _countdownController.add(remaining);

      if (remaining <= 0) {
        timer.cancel();
        _countdownTimer = null;
        _fireAlert();
      }
    });
  }

  /// Cancel the current countdown (user pressed "I'm OK").
  void cancelFallAlert() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _pendingAlertType = null;
    _pendingAlertConfidence = null;
    _countdownController.add(-1); // Signal cancellation.
  }

  void _fireAlert() {
    if (_pendingAlertType == null) return;

    _alertController.add(MovementAlert(
      type: _pendingAlertType!,
      confidence: _pendingAlertConfidence ?? 0.0,
      timestamp: DateTime.now(),
    ));

    _pendingAlertType = null;
    _pendingAlertConfidence = null;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Math Helpers
  // ══════════════════════════════════════════════════════════════════════════

  double _stdDev(List<double> values, double mean) {
    final sumSqDiff =
        values.fold<double>(0.0, (sum, v) => sum + (v - mean) * (v - mean));
    return math.sqrt(sumSqDiff / values.length);
  }

  int _zeroCrossings(List<double> values, double mean) {
    int count = 0;
    for (int i = 1; i < values.length; i++) {
      if ((values[i - 1] - mean).sign != (values[i] - mean).sign) {
        count++;
      }
    }
    return count;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // Cleanup
  // ══════════════════════════════════════════════════════════════════════════

  void dispose() {
    stopDetection();
    _resultController.close();
    _alertController.close();
    _countdownController.close();
  }
}
