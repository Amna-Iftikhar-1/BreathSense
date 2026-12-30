import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../services/database_service.dart';
import '../models/prediction_result.dart';
import '../theme/app_theme.dart';

/// SCREEN 5 — History Screen
/// Shows THIS user's previous tests from /users/{uid}/history, newest first.
/// Updates live when a new test finishes; pull down to refresh.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final DatabaseService _dbService = DatabaseService();
  late Stream<List<PredictionResult>> _historyStream;

  @override
  void initState() {
    super.initState();
    _historyStream = _dbService.userHistoryStream;
  }

  Future<void> _refresh() async {
    setState(() => _historyStream = _dbService.userHistoryStream);
    await Future.delayed(const Duration(milliseconds: 600));
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<PredictionResult>>(
      stream: _historyStream,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData;
        final history = snapshot.data ?? const <PredictionResult>[];

        return RefreshIndicator(
          color: AppColors.primary,
          onRefresh: _refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: _Header(history: history)),
              if (loading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (snapshot.hasError)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: 'Couldn\'t load history',
                    message: 'Check your internet connection,\n'
                        'then pull down to try again.',
                  ),
                )
              else if (history.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyState(
                    icon: Icons.history_toggle_off_rounded,
                    title: 'No tests yet',
                    message: 'Your breath-test results will appear\n'
                        'here after you complete a test.',
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
                  sliver: SliverList.separated(
                    itemCount: history.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) => _HistoryCard(
                      result: history[index],
                      number: history.length - index,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Header with summary stats
// ─────────────────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  final List<PredictionResult> history;
  const _Header({required this.history});

  @override
  Widget build(BuildContext context) {
    final total = history.length;
    final diabetic =
        history.where((r) => r.isClassification && r.isDiabetic).length;
    final normal =
        history.where((r) => r.isClassification && !r.isDiabetic).length;

    return GradientHeader(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Test History',
            style: GoogleFonts.poppins(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          Text(
            'All your previous breath screenings',
            style: GoogleFonts.poppins(
              fontSize: 13,
              color: Colors.white.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _StatBox(label: 'Total tests', value: '$total'),
              const SizedBox(width: 10),
              _StatBox(
                label: 'Non-Diabetic',
                value: '$normal',
                dot: AppColors.mint,
              ),
              const SizedBox(width: 10),
              _StatBox(
                label: 'Diabetic',
                value: '$diabetic',
                dot: const Color(0xFFFF8A80),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label;
  final String value;
  final Color? dot;

  const _StatBox({required this.label, required this.value, this.dot});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: GoogleFonts.poppins(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            Row(
              children: [
                if (dot != null) ...[
                  Container(
                    width: 7,
                    height: 7,
                    decoration:
                        BoxDecoration(shape: BoxShape.circle, color: dot),
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 10.5,
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Empty / error state
// ─────────────────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primary.withValues(alpha: 0.08),
            ),
            child: Icon(icon, size: 46, color: AppColors.primary),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            style: GoogleFonts.poppins(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 13,
              height: 1.5,
              color: AppColors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// History Card
// ─────────────────────────────────────────────────────────────────────────────

class _HistoryCard extends StatelessWidget {
  final PredictionResult result;
  final int number;

  const _HistoryCard({required this.result, required this.number});

  @override
  Widget build(BuildContext context) {
    final isDiabetic = result.isDiabetic;
    final classified = result.isClassification;
    final color = !classified
        ? AppColors.primaryDark
        : isDiabetic
            ? AppColors.diabetic
            : AppColors.nonDiabetic;

    String date = result.timestamp;
    String time = '';
    try {
      final dt = DateTime.parse(result.timestamp).toLocal();
      date = DateFormat('EEE, MMM d, y').format(dt);
      time = DateFormat('h:mm a').format(dt);
    } catch (_) {}

    final hasSensorData =
        result.mq135 != null || result.tgs822 != null || result.mq7 != null;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppShadows.soft,
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 5, color: color),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconTile(
                          icon: !classified
                              ? Icons.fact_check_outlined
                              : isDiabetic
                                  ? Icons.warning_amber_rounded
                                  : Icons.verified_rounded,
                          color: color,
                          size: 42,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                result.result,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: color,
                                ),
                              ),
                              Text(
                                time.isEmpty ? date : '$date · $time',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 11.5,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              classified
                                  ? '${result.confidence.toStringAsFixed(1)}%'
                                  : '—',
                              style: GoogleFonts.poppins(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: AppColors.text,
                              ),
                            ),
                            Text(
                              'Test #$number',
                              style: GoogleFonts.poppins(
                                fontSize: 10.5,
                                color: AppColors.faint,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (classified) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: (result.confidence / 100).clamp(0.0, 1.0),
                        minHeight: 5,
                        backgroundColor: color.withValues(alpha: 0.1),
                        valueColor: AlwaysStoppedAnimation<Color>(color),
                      ),
                    ),
                    ],
                    if (hasSensorData) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (result.mq135 != null)
                            _Chip(
                              label: 'Alcohol',
                              value: result.mq135!,
                              color: AppColors.alcohol,
                            ),
                          if (result.tgs822 != null)
                            _Chip(
                              label: 'Acetone',
                              value: result.tgs822!,
                              color: AppColors.acetone,
                            ),
                          if (result.mq7 != null)
                            _Chip(
                              label: 'CO',
                              value: result.mq7!,
                              color: AppColors.carbon,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final double value;
  final Color color;

  const _Chip({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    final v = value.toStringAsFixed(0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label ',
              style: GoogleFonts.poppins(
                fontSize: 11,
                color: color,
                fontWeight: FontWeight.w500,
              ),
            ),
            TextSpan(
              text: '$v mV',
              style: GoogleFonts.poppins(
                fontSize: 11,
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
