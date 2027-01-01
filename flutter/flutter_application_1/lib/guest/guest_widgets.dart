import 'package:material_ui/material_ui.dart';

import 'guest_models.dart';

const guestNavy = Color(0xFF123B72);
const guestBlue = Color(0xFF2463D3);
const guestIncomeGreen = Color(0xFF15803D);
const guestExpenseRed = Color(0xFFB91C1C);

class GuestSyncBadge extends StatelessWidget {
  const GuestSyncBadge({
    super.key,
    required this.state,
    this.onTap,
    this.compact = false,
  });

  final GuestSyncState state;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon) = switch (state) {
      GuestSyncState.synced => (
        const Color(0xFFE8F5E9),
        const Color(0xFF1B5E20),
        Icons.cloud_done_outlined,
      ),
      GuestSyncState.syncing => (
        const Color(0xFFE3F2FD),
        guestBlue,
        Icons.sync,
      ),
      GuestSyncState.pendingSync => (
        const Color(0xFFFFF8E1),
        const Color(0xFF92400E),
        Icons.cloud_upload_outlined,
      ),
      GuestSyncState.offline => (
        const Color(0xFFEEF2F7),
        const Color(0xFF475569),
        Icons.cloud_off_outlined,
      ),
      GuestSyncState.syncFailed => (
        const Color(0xFFFEE2E2),
        const Color(0xFF991B1B),
        Icons.sync_problem_outlined,
      ),
    };

    final chip = Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 6,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (state == GuestSyncState.syncing)
            SizedBox(
              width: compact ? 12 : 14,
              height: compact ? 12 : 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg),
            )
          else
            Icon(icon, size: compact ? 13 : 15, color: fg),
          const SizedBox(width: 5),
          Text(
            state.label,
            style: TextStyle(
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return chip;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: chip,
    );
  }
}

class GuestModeBanner extends StatelessWidget {
  const GuestModeBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E3252) : const Color(0xFFEAF1FC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (isDark ? const Color(0xFF5A8BE0) : guestBlue).withValues(
            alpha: 0.25,
          ),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.offline_pin_outlined,
            size: 20,
            color: isDark ? const Color(0xFF93C5FD) : guestNavy,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Offline Money Tracker · Records save on this device first and sync when online.',
              style: TextStyle(
                fontSize: 12.5,
                color: isDark ? const Color(0xFFDBEAFE) : guestNavy,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class GuestMetricTile extends StatelessWidget {
  const GuestMetricTile({
    super.key,
    required this.label,
    required this.value,
    required this.color,
    this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.04)
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
