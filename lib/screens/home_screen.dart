import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/auth_provider.dart';
import '../services/database_service.dart';
import '../models/sensor_reading.dart';
import '../models/prediction_result.dart';
import '../theme/app_theme.dart';
import 'history_screen.dart';
import 'profile_screen.dart';

/// SCREEN 4 — Home Screen (Main Dashboard)
/// Bottom-nav host for Dashboard, History, and Profile tabs.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  final DatabaseService _dbService = DatabaseService();

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: IndexedStack(
          index: _currentIndex,
          children: [
            _DashboardTab(
              dbService: _dbService,
              onOpenProfile: () => setState(() => _currentIndex = 2),
            ),
            const HistoryScreen(),
            const ProfileScreen(),
          ],
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: AppColors.navy.withValues(alpha: 0.06),
                blurRadius: 20,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: NavigationBar(
            selectedIndex: _currentIndex,
            onDestinationSelected: (i) => setState(() => _currentIndex = i),
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            indicatorColor: AppColors.primary.withValues(alpha: 0.12),
            height: 68,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined, color: AppColors.muted),
                selectedIcon:
                    Icon(Icons.home_rounded, color: AppColors.primary),
                label: 'Home',
              ),
              NavigationDestination(
                icon: Icon(Icons.history_rounded, color: AppColors.muted),
                selectedIcon:
                    Icon(Icons.history_rounded, color: AppColors.primary),
                label: 'History',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline_rounded,
                    color: AppColors.muted),
                selectedIcon:
                    Icon(Icons.person_rounded, color: AppColors.primary),
                label: 'Profile',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Dashboard Tab — Controlled test flow
// ─────────────────────────────────────────────────────────────────────────────

class _DashboardTab extends StatefulWidget {
  final DatabaseService dbService;
  final VoidCallback onOpenProfile;

  const _DashboardTab({required this.dbService, required this.onOpenProfile});

  @override
  State<_DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<_DashboardTab> {
  // ── Test-flow state ─────────────────────────────────────────────────────
  String _currentTestId = '';
  String _testStatus = 'idle';
  PredictionResult? _testResult;
  SensorReading? _sensorReading;
  DateTime? _sensorUpdatedAt;
  bool _buttonsDisabled = false;

  // ── Data-collection mode (hospital volunteers) ──────────────────────────
  bool _collectMode = false;
  String? _group; // 'diabetic' | 'healthy' | 'blank'
  final TextEditingController _volIdCtrl = TextEditingController();
  final TextEditingController _bglCtrl = TextEditingController();
  final Map<String, int> _sessionCounts = {};
  String? _activeVolunteer; // id of the test in progress (collect mode)

  // ── Subscriptions ────────────────────────────────────────────────────────
  StreamSubscription<String>? _statusSub;
  StreamSubscription<PredictionResult?>? _latestSub;
  StreamSubscription<SensorReading?>? _sensorSub;
  Timer? _timeoutTimer;

  @override
  void initState() {
    super.initState();
    _subscribeToStatus();
    _subscribeToLatest();
    _subscribeToSensor();
  }

  void _subscribeToStatus() {
    _statusSub = widget.dbService.testControlStatusStream.listen((status) {
      if (!mounted) return;
      setState(() => _testStatus = status);

      if (status == 'done' || status == 'error') {
        _cancelTimeout();
        setState(() {
          _buttonsDisabled = false;
          final id = _activeVolunteer;
          if (status == 'done' && id != null) {
            _sessionCounts[id] = (_sessionCounts[id] ?? 0) + 1;
          }
          _activeVolunteer = null;
        });
      }
    });
  }

  void _subscribeToLatest() {
    _latestSub = widget.dbService.userLatestStream.listen((result) {
      if (!mounted) return;
      // Only show result if it belongs to the current test
      if (result != null &&
          _currentTestId.isNotEmpty &&
          result.testId == _currentTestId) {
        setState(() => _testResult = result);
      }
    });
  }

  void _subscribeToSensor() {
    _sensorSub = widget.dbService.sensorReadingStream.listen((reading) {
      if (!mounted) return;
      setState(() {
        _sensorReading = reading;
        if (reading != null) _sensorUpdatedAt = DateTime.now();
      });
    });
  }

  // ── Actions ──────────────────────────────────────────────────────────────

  /// Volunteer details for collect mode, or null if something is missing.
  Map<String, dynamic>? _volunteerOrWarn() {
    if (_group == null) {
      showAppSnack(context, 'Choose Diabetic, Healthy or Blank first');
      return null;
    }
    if (_group == 'blank') {
      return {'person_id': 'BLANK', 'label': '', 'bgl': ''};
    }
    final id = _volIdCtrl.text.trim().toUpperCase();
    if (id.isEmpty) {
      showAppSnack(context, 'Enter the volunteer ID (e.g. V01)');
      return null;
    }
    final bgl = double.tryParse(_bglCtrl.text.trim());
    return {
      'person_id': id,
      'label': _group == 'diabetic' ? 1 : 0,
      'bgl': bgl ?? '',
    };
  }

  Future<void> _startTest() async {
    if (_buttonsDisabled) return;
    Map<String, dynamic>? volunteer;
    if (_collectMode) {
      volunteer = _volunteerOrWarn();
      if (volunteer == null) return;
    }
    FocusScope.of(context).unfocus();
    HapticFeedback.mediumImpact();
    _activeVolunteer = volunteer?['person_id'] as String?;
    final testId = DateTime.now().millisecondsSinceEpoch.toString();
    setState(() {
      _currentTestId = testId;
      _testResult = null;
      _sensorReading = null;
      _buttonsDisabled = true;
      _testStatus = 'calibrating';
    });
    try {
      await widget.dbService.startTest(testId: testId, volunteer: volunteer);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _testStatus = 'error';
        _buttonsDisabled = false;
      });
      return;
    }
    // 150-second timeout (covers sensor warm-up + stable-baseline wait)
    _timeoutTimer?.cancel();
    _timeoutTimer = Timer(const Duration(seconds: 150), () {
      if (!mounted) return;
      if (_testStatus != 'done') {
        setState(() {
          _testStatus = 'error';
          _buttonsDisabled = false;
        });
      }
    });
  }

  Future<void> _resetTest() async {
    _cancelTimeout();
    _activeVolunteer = null;
    setState(() {
      _currentTestId = '';
      _testResult = null;
      _sensorReading = null;
      _testStatus = 'idle';
      _buttonsDisabled = false;
    });
    try {
      await widget.dbService.resetTest();
    } catch (_) {}
  }

  void _cancelTimeout() {
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _latestSub?.cancel();
    _sensorSub?.cancel();
    _cancelTimeout();
    _volIdCtrl.dispose();
    _bglCtrl.dispose();
    super.dispose();
  }

  // ── Status helpers ────────────────────────────────────────────────────────

  _StatusData _statusFor(String status) {
    switch (status) {
      case 'calibrating':
        return const _StatusData(
          icon: Icons.tune_rounded,
          label: 'CALIBRATING',
          message: 'Calibrating… keep the device in clean air',
          active: true,
          spinning: true,
        );
      case 'ready':
        return const _StatusData(
          icon: Icons.air_rounded,
          label: 'EXHALE NOW',
          message: 'Exhale slowly into the sensor now',
          active: true,
          spinning: false,
        );
      case 'reading':
        return const _StatusData(
          icon: Icons.graphic_eq_rounded,
          label: 'READING',
          message: 'Reading your breath sample…',
          active: true,
          spinning: true,
        );
      case 'processing':
        return const _StatusData(
          icon: Icons.psychology_outlined,
          label: 'ANALYSING',
          message: 'AI model is analysing your sample…',
          active: true,
          spinning: true,
        );
      case 'done':
        return const _StatusData(
          icon: Icons.replay_rounded,
          label: 'TEST AGAIN',
          message: 'Test complete — see your result below',
          active: false,
          spinning: false,
        );
      case 'error':
        return const _StatusData(
          icon: Icons.refresh_rounded,
          label: 'TRY AGAIN',
          message: 'Something went wrong. Tap to try again or reset.',
          active: false,
          spinning: false,
          isError: true,
        );
      default: // idle
        return const _StatusData(
          icon: Icons.play_arrow_rounded,
          label: 'START TEST',
          message: 'Tap the button to begin your breath test',
          active: false,
          spinning: false,
        );
    }
  }

  int get _stepIndex {
    switch (_testStatus) {
      case 'calibrating':
        return 0;
      case 'ready':
        return 1;
      case 'reading':
        return 2;
      case 'processing':
        return 3;
      case 'done':
        return 4;
      default:
        return -1;
    }
  }

  bool get _canStart =>
      !_buttonsDisabled &&
      (_testStatus == 'idle' || _testStatus == 'done' || _testStatus == 'error');

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  // ── Data-collection card ──────────────────────────────────────────────────

  Widget _collectionCard() {
    final locked = _buttonsDisabled;
    final id = _group == 'blank'
        ? 'BLANK'
        : _volIdCtrl.text.trim().toUpperCase();
    final done = _sessionCounts[id] ?? 0;

    Widget chip(String value, String label, IconData icon, Color color) {
      final selected = _group == value;
      return ChoiceChip(
        selected: selected,
        onSelected: locked ? null : (_) => setState(() => _group = value),
        avatar: Icon(icon, size: 16, color: selected ? Colors.white : color),
        label: Text(label),
        labelStyle: GoogleFonts.poppins(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : color,
        ),
        selectedColor: color,
        backgroundColor: color.withValues(alpha: 0.08),
        showCheckmark: false,
        side: BorderSide(color: color.withValues(alpha: 0.3)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      );
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            icon: Icons.volunteer_activism_outlined,
            title: 'Data collection mode',
            trailing: Switch(
              value: _collectMode,
              activeTrackColor: AppColors.primary,
              onChanged: locked
                  ? null
                  : (v) => setState(() => _collectMode = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 28, top: 2),
            child: Text(
              _collectMode
                  ? 'Samples are saved for model training. No laptop needed.'
                  : 'Turn on to record labelled volunteer samples.',
              style: GoogleFonts.poppins(fontSize: 11.5, color: AppColors.muted),
            ),
          ),
          if (_collectMode) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                chip('diabetic', 'Diabetic', Icons.monitor_heart_outlined,
                    AppColors.diabetic),
                chip('healthy', 'Healthy', Icons.favorite_border_rounded,
                    AppColors.nonDiabetic),
                chip('blank', 'Blank (no breath)', Icons.air_rounded,
                    AppColors.muted),
              ],
            ),
            if (_group != 'blank') ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: AppTextField(
                      controller: _volIdCtrl,
                      label: 'Volunteer ID',
                      hint: 'V01',
                      icon: Icons.badge_outlined,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: AppTextField(
                      controller: _bglCtrl,
                      label: 'Glucose',
                      hint: 'mg/dL',
                      icon: Icons.water_drop_outlined,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputAction: TextInputAction.done,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.checklist_rounded,
                      size: 18, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      id.isEmpty
                          ? 'Enter an ID, then do 3 tests per volunteer.'
                          : '$id: $done of 3 tests saved this session',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    final displayName = user?.displayName?.trim() ?? '';
    final name = displayName.isNotEmpty
        ? displayName.split(' ').first
        : (user?.email?.split('@').first ?? 'there');
    final status = _statusFor(_testStatus);

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        children: [
          // ── Header with breath button ───────────────────────────────────
          GradientHeader(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 26),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _greeting,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              color: Colors.white.withValues(alpha: 0.75),
                            ),
                          ),
                          Text(
                            'Hi, $name',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: widget.onOpenProfile,
                      child: CircleAvatar(
                        radius: 22,
                        backgroundColor: Colors.white.withValues(alpha: 0.18),
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: GoogleFonts.poppins(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _BreathButton(
                  data: status,
                  onTap: _canStart ? _startTest : null,
                ),
                const SizedBox(height: 6),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Container(
                    key: ValueKey(_testStatus),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                    decoration: BoxDecoration(
                      color: status.isError
                          ? AppColors.diabetic.withValues(alpha: 0.85)
                          : Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          status.isError
                              ? Icons.error_outline_rounded
                              : Icons.info_outline_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            status.message,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.poppins(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
            child: Column(
              children: [
                // ── Data collection (hospital volunteers) ────────────────
                _collectionCard(),
                const SizedBox(height: 16),

                // ── Progress card ─────────────────────────────────────────
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionTitle(
                        icon: Icons.timeline_rounded,
                        title: 'Test Progress',
                        trailing: TextButton.icon(
                          onPressed: _buttonsDisabled ? null : _resetTest,
                          icon: const Icon(Icons.restart_alt_rounded,
                              size: 18),
                          label: Text(
                            'Reset',
                            style: GoogleFonts.poppins(
                                fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            disabledForegroundColor: AppColors.faint,
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      _StepTracker(step: _stepIndex),
                      if (_testStatus == 'idle') ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.lightbulb_outline_rounded,
                                  size: 18, color: AppColors.primary),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Keep the device in clean air while it '
                                  'calibrates, then exhale steadily when '
                                  'prompted. The AI result appears here.',
                                  style: GoogleFonts.poppins(
                                    fontSize: 12,
                                    height: 1.5,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // ── Result card ───────────────────────────────────────────
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 400),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SizeTransition(sizeFactor: anim, child: child),
                  ),
                  child: _testResult != null
                      ? Padding(
                          key: ValueKey(_testResult!.timestamp),
                          padding: const EdgeInsets.only(bottom: 16),
                          child: _ResultCard(prediction: _testResult!),
                        )
                      : const SizedBox.shrink(key: ValueKey('no-result')),
                ),

                // ── Sensor card ───────────────────────────────────────────
                if (_sensorReading != null || _testStatus != 'idle')
                  _SensorCard(
                    reading: _sensorReading,
                    updatedAt: _sensorUpdatedAt,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Status data
// ─────────────────────────────────────────────────────────────────────────────

class _StatusData {
  final IconData icon;
  final String label;
  final String message;
  final bool active;
  final bool spinning;
  final bool isError;

  const _StatusData({
    required this.icon,
    required this.label,
    required this.message,
    required this.active,
    required this.spinning,
    this.isError = false,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// Big circular "breath" button with pulse rings while a test runs
// ─────────────────────────────────────────────────────────────────────────────

class _BreathButton extends StatefulWidget {
  final _StatusData data;
  final VoidCallback? onTap;

  const _BreathButton({required this.data, this.onTap});

  @override
  State<_BreathButton> createState() => _BreathButtonState();
}

class _BreathButtonState extends State<_BreathButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _BreathButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    // Pulse while running, and gently when idle to invite a tap
    final shouldPulse = widget.data.active || widget.onTap != null;
    if (shouldPulse && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!shouldPulse && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    const inner = 136.0;
    final accent = d.isError ? AppColors.diabetic : AppColors.primary;

    return SizedBox(
      width: 230,
      height: 230,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Pulse rings
          AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              return Stack(
                alignment: Alignment.center,
                children: [
                  for (final offset in const [0.0, 0.5])
                    Builder(builder: (_) {
                      final t = (_pulse.value + offset) % 1.0;
                      final strength = d.active ? 0.40 : 0.22;
                      return Container(
                        width: inner + 90 * t,
                        height: inner + 90 * t,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.white
                              .withValues(alpha: strength * 0.25 * (1 - t)),
                          border: Border.all(
                            color: Colors.white
                                .withValues(alpha: strength * (1 - t)),
                            width: 1.5,
                          ),
                        ),
                      );
                    }),
                ],
              );
            },
          ),
          // Static halo
          Container(
            width: inner + 22,
            height: inner + 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.12),
            ),
          ),
          // Spinner ring while busy
          if (d.spinning)
            const SizedBox(
              width: inner + 12,
              height: inner + 12,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                valueColor: AlwaysStoppedAnimation<Color>(AppColors.mint),
              ),
            ),
          // Button
          Material(
            color: Colors.white,
            shape: const CircleBorder(),
            elevation: 10,
            shadowColor: AppColors.navy.withValues(alpha: 0.5),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: widget.onTap,
              child: SizedBox(
                width: inner,
                height: inner,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: Icon(
                        d.icon,
                        key: ValueKey(d.icon),
                        size: 46,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          d.label,
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                            color: accent,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Step tracker: Calibrate → Exhale → Read → Analyse
// ─────────────────────────────────────────────────────────────────────────────

class _StepTracker extends StatelessWidget {
  /// -1 = not started, 0..3 = current step, 4 = all done.
  final int step;
  const _StepTracker({required this.step});

  static const _labels = ['Calibrate', 'Exhale', 'Read', 'Analyse'];
  static const _icons = [
    Icons.tune_rounded,
    Icons.air_rounded,
    Icons.graphic_eq_rounded,
    Icons.psychology_outlined,
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(_labels.length, (i) {
        final done = i < step;
        final current = i == step;
        final reached = i <= step;
        final color = reached ? AppColors.primary : AppColors.faint;

        Widget line(bool visible, bool lit) => Expanded(
              child: Container(
                height: 3,
                decoration: BoxDecoration(
                  color: !visible
                      ? Colors.transparent
                      : lit
                          ? AppColors.primary
                          : AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            );

        return Expanded(
          child: Column(
            children: [
              Row(
                children: [
                  line(i > 0, reached),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: done
                          ? AppColors.primary
                          : current
                              ? AppColors.primary.withValues(alpha: 0.12)
                              : Colors.white,
                      border: Border.all(
                        color: reached ? AppColors.primary : AppColors.border,
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      done ? Icons.check_rounded : _icons[i],
                      size: 18,
                      color: done ? Colors.white : color,
                    ),
                  ),
                  line(i < _labels.length - 1, i < step),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _labels[i],
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  fontWeight: current ? FontWeight.w600 : FontWeight.w500,
                  color: reached ? AppColors.text : AppColors.faint,
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Result Card
// ─────────────────────────────────────────────────────────────────────────────

class _ResultCard extends StatelessWidget {
  final PredictionResult prediction;
  const _ResultCard({required this.prediction});

  @override
  Widget build(BuildContext context) {
    final isDiabetic = prediction.isDiabetic;
    final classified = prediction.isClassification;
    final color = !classified
        ? AppColors.primaryDark
        : isDiabetic
            ? AppColors.diabetic
            : AppColors.nonDiabetic;
    final confidence = (prediction.confidence / 100).clamp(0.0, 1.0);
    final showConfidence = classified && prediction.confidence > 0;

    String formattedTime = prediction.timestamp;
    try {
      formattedTime = DateFormat('MMM d, y · h:mm a')
          .format(DateTime.parse(prediction.timestamp).toLocal());
    } catch (_) {}

    final hasSensorData = prediction.mq135 != null ||
        prediction.tgs822 != null ||
        prediction.mq7 != null;

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Coloured header ───────────────────────────────────────────
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color, Color.lerp(color, AppColors.navy, 0.45)!],
              ),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(22)),
            ),
            child: Row(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.2),
                  ),
                  child: Icon(
                    !classified
                        ? Icons.fact_check_outlined
                        : isDiabetic
                            ? Icons.warning_amber_rounded
                            : Icons.verified_rounded,
                    color: Colors.white,
                    size: 32,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        classified ? 'AI PREDICTION' : 'TEST RESULT',
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.75),
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          prediction.result,
                          style: GoogleFonts.poppins(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      Text(
                        formattedTime,
                        style: GoogleFonts.poppins(
                          fontSize: 11.5,
                          color: Colors.white.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Confidence bar (only for a real classification)
                if (!showConfidence)
                  Text(
                    prediction.result.toLowerCase().contains('no breath')
                        ? 'The sensors did not detect an exhale. Breathe '
                            'steadily onto the sensors during "Exhale now" '
                            'and try again.'
                        : 'Your breath sample was saved for the study. '
                            'Live classification is turned on once the '
                            'device-specific model is trained.',
                    style: GoogleFonts.poppins(
                      fontSize: 12.5,
                      height: 1.5,
                      color: AppColors.muted,
                    ),
                  ),
                if (showConfidence) ...[
                Row(
                  children: [
                    Text(
                      'Model confidence',
                      style: GoogleFonts.poppins(
                          fontSize: 13, color: AppColors.muted),
                    ),
                    const Spacer(),
                    Text(
                      '${prediction.confidence.toStringAsFixed(1)}%',
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: confidence),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) => LinearProgressIndicator(
                      value: v,
                      minHeight: 10,
                      backgroundColor: color.withValues(alpha: 0.12),
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  ),
                ),
                ],

                if (hasSensorData) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Breath sample (peak sensor voltage)',
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _SensorTile(
                          icon: Icons.local_bar_outlined,
                          gas: 'Alcohol',
                          sensor: 'MQ-135',
                          value: prediction.mq135,
                          color: AppColors.alcohol,
                          compact: true,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SensorTile(
                          icon: Icons.science_outlined,
                          gas: 'Acetone',
                          sensor: 'TGS-822',
                          value: prediction.tgs822,
                          color: AppColors.acetone,
                          compact: true,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SensorTile(
                          icon: Icons.cloud_outlined,
                          gas: 'CO',
                          sensor: 'MQ-7',
                          value: prediction.mq7,
                          color: AppColors.carbon,
                          compact: true,
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 16),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline_rounded,
                          size: 16, color: AppColors.warning),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Research prototype — not a medical diagnosis. '
                          'Consult a healthcare professional for a clinical '
                          'assessment.',
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            height: 1.45,
                            color: const Color(0xFF8A5A00),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Live sensor card
// ─────────────────────────────────────────────────────────────────────────────

class _SensorCard extends StatelessWidget {
  final SensorReading? reading;
  final DateTime? updatedAt;

  const _SensorCard({this.reading, this.updatedAt});

  @override
  Widget build(BuildContext context) {
    final live = reading != null;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            icon: Icons.sensors_rounded,
            title: 'Live Sensors',
            trailing: _LiveBadge(live: live),
          ),
          if (live && updatedAt != null)
            Padding(
              padding: const EdgeInsets.only(left: 28, top: 2),
              child: Text(
                'Updated ${DateFormat('h:mm:ss a').format(updatedAt!)}',
                style:
                    GoogleFonts.poppins(fontSize: 11, color: AppColors.faint),
              ),
            ),
          const SizedBox(height: 14),
          if (!live)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 22),
              decoration: BoxDecoration(
                color: AppColors.field,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Waiting for sensor data…',
                    style: GoogleFonts.poppins(
                        fontSize: 12.5, color: AppColors.muted),
                  ),
                ],
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: _SensorTile(
                    icon: Icons.local_bar_outlined,
                    gas: 'Alcohol',
                    sensor: 'MQ-135',
                    value: reading!.mq135,
                    color: AppColors.alcohol,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SensorTile(
                    icon: Icons.science_outlined,
                    gas: 'Acetone',
                    sensor: 'TGS-822',
                    value: reading!.tgs822,
                    color: AppColors.acetone,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SensorTile(
                    icon: Icons.cloud_outlined,
                    gas: 'CO',
                    sensor: 'MQ-7',
                    value: reading!.mq7,
                    color: AppColors.carbon,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  final bool live;
  const _LiveBadge({required this.live});

  @override
  Widget build(BuildContext context) {
    final color = live ? AppColors.nonDiabetic : AppColors.faint;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
          const SizedBox(width: 6),
          Text(
            live ? 'LIVE' : 'WAITING',
            style: GoogleFonts.poppins(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _SensorTile extends StatelessWidget {
  final IconData icon;
  final String gas;
  final String sensor;
  final double? value;
  final Color color;
  final bool compact;

  const _SensorTile({
    required this.icon,
    required this.gas,
    required this.sensor,
    required this.value,
    required this.color,
    this.compact = false,
  });

  String get _formatted {
    final v = value;
    if (v == null) return '—';
    return v.toStringAsFixed(0);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(compact ? 10 : 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!compact) ...[
            IconTile(icon: icon, color: color, size: 32),
            const SizedBox(height: 10),
          ],
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: _formatted,
                    style: GoogleFonts.poppins(
                      fontSize: compact ? 16 : 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  TextSpan(
                    text: ' mV',
                    style: GoogleFonts.poppins(
                      fontSize: 10.5,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            gas,
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          Text(
            sensor,
            style: GoogleFonts.poppins(fontSize: 10, color: AppColors.faint),
          ),
        ],
      ),
    );
  }
}
