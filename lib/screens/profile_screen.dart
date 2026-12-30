import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';
import 'login_screen.dart';

/// SCREEN 6 — Profile Screen
/// User details, app/model information, sensor setup, disclaimer and logout.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _confirmLogout(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        icon: const Icon(Icons.logout_rounded, color: AppColors.diabetic),
        title: Text(
          'Log out?',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
        ),
        content: Text(
          'You will need to sign in again to run a test.',
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(fontSize: 13.5, color: AppColors.muted),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel',
                style: GoogleFonts.poppins(color: AppColors.muted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.diabetic,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Log out',
                style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await auth.logout();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => const LoginScreen(),
        transitionsBuilder: (_, anim, __, child) =>
            FadeTransition(opacity: anim, child: child),
        transitionDuration: const Duration(milliseconds: 400),
      ),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.user;
    final email = user?.email ?? 'Not logged in';
    final displayName = user?.displayName?.isNotEmpty == true
        ? user!.displayName!
        : email.split('@').first;
    final verified = user?.emailVerified == true;
    final uid = user?.uid ?? '';

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        children: [
          // ── Header ──────────────────────────────────────────────────────
          GradientHeader(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 30),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: Colors.white.withValues(alpha: 0.5), width: 2),
                  ),
                  child: CircleAvatar(
                    radius: 44,
                    backgroundColor: Colors.white,
                    child: Text(
                      displayName.isNotEmpty
                          ? displayName[0].toUpperCase()
                          : '?',
                      style: GoogleFonts.poppins(
                        fontSize: 36,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  displayName,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  email,
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        verified
                            ? Icons.verified_rounded
                            : Icons.error_outline_rounded,
                        size: 15,
                        color: verified ? AppColors.mint : Colors.amberAccent,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        verified ? 'Verified account' : 'Email not verified',
                        style: GoogleFonts.poppins(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
            child: Column(
              children: [
                // ── Account ───────────────────────────────────────────────
                AppCard(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 18, vertical: 8),
                  child: Column(
                    children: [
                      _InfoRow(
                        icon: Icons.mail_outline_rounded,
                        label: 'Email',
                        value: email,
                      ),
                      const Divider(),
                      _InfoRow(
                        icon: Icons.fingerprint_rounded,
                        label: 'User ID',
                        value: uid.length > 10
                            ? '${uid.substring(0, 10)}…'
                            : (uid.isEmpty ? '—' : uid),
                        trailing: uid.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Copy',
                                icon: const Icon(Icons.copy_rounded,
                                    size: 18, color: AppColors.faint),
                                onPressed: () {
                                  Clipboard.setData(ClipboardData(text: uid));
                                  showAppSnack(context, 'User ID copied',
                                      error: false);
                                },
                              ),
                      ),
                      const Divider(),
                      const _InfoRow(
                        icon: Icons.info_outline_rounded,
                        label: 'App Version',
                        value: 'BreathSense v1.0',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // ── About ─────────────────────────────────────────────────
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionTitle(
                        icon: Icons.biotech_outlined,
                        title: 'About BreathSense',
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'BreathSense uses three gas sensors (MQ-135, TGS-822, '
                        'MQ-7) to detect Alcohol, Acetone and Carbon Monoxide '
                        'in exhaled breath. An AI model classifies the breath '
                        'pattern as Diabetic or Non-Diabetic.',
                        style: GoogleFonts.poppins(
                          fontSize: 12.5,
                          color: AppColors.muted,
                          height: 1.65,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Row(
                        children: [
                          Expanded(
                            child: _MetricBox(
                              label: 'Algorithm',
                              value: 'Random Forest',
                              icon: Icons.account_tree_outlined,
                              color: AppColors.primary,
                            ),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: _MetricBox(
                              label: 'Accuracy',
                              value: '93.39%',
                              icon: Icons.insights_rounded,
                              color: AppColors.nonDiabetic,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // ── Sensors ───────────────────────────────────────────────
                const AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionTitle(
                        icon: Icons.sensors_rounded,
                        title: 'Sensor Configuration',
                      ),
                      SizedBox(height: 14),
                      _SensorRow(
                        icon: Icons.local_bar_outlined,
                        sensor: 'MQ-135',
                        detects: 'Alcohol / Ammonia',
                        color: AppColors.alcohol,
                      ),
                      SizedBox(height: 12),
                      _SensorRow(
                        icon: Icons.science_outlined,
                        sensor: 'TGS-822',
                        detects: 'Acetone / Organic solvents',
                        color: AppColors.acetone,
                      ),
                      SizedBox(height: 12),
                      _SensorRow(
                        icon: Icons.cloud_outlined,
                        sensor: 'MQ-7',
                        detects: 'Carbon Monoxide',
                        color: AppColors.carbon,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // ── Disclaimer ────────────────────────────────────────────
                AppCard(
                  color: const Color(0xFFFFF8EC),
                  border: Border.all(
                      color: AppColors.warning.withValues(alpha: 0.35)),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const IconTile(
                        icon: Icons.health_and_safety_outlined,
                        color: AppColors.warning,
                        size: 40,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Medical Disclaimer',
                              style: GoogleFonts.poppins(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF8A5A00),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'This app is a research prototype. Results are '
                              'for screening only and do not replace a '
                              'clinical diagnosis. Always consult a qualified '
                              'doctor.',
                              style: GoogleFonts.poppins(
                                fontSize: 12,
                                height: 1.55,
                                color: const Color(0xFF7A5C2E),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // ── Logout ────────────────────────────────────────────────
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: OutlinedButton.icon(
                    onPressed: () => _confirmLogout(context),
                    icon: const Icon(Icons.logout_rounded),
                    label: Text(
                      'Log out',
                      style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.diabetic,
                      backgroundColor: Colors.white,
                      side: BorderSide(
                        color: AppColors.diabetic.withValues(alpha: 0.4),
                        width: 1.4,
                      ),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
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
// Reusable widgets
// ─────────────────────────────────────────────────────────────────────────────

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Widget? trailing;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          IconTile(icon: icon, color: AppColors.primary, size: 38),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style:
                      GoogleFonts.poppins(fontSize: 11, color: AppColors.faint),
                ),
                Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.text,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _MetricBox extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _MetricBox({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.poppins(
                      fontSize: 10.5, color: AppColors.muted),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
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

class _SensorRow extends StatelessWidget {
  final IconData icon;
  final String sensor;
  final String detects;
  final Color color;

  const _SensorRow({
    required this.icon,
    required this.sensor,
    required this.detects,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconTile(icon: icon, color: color, size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                sensor,
                style: GoogleFonts.poppins(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text,
                ),
              ),
              Text(
                detects,
                style:
                    GoogleFonts.poppins(fontSize: 11.5, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
