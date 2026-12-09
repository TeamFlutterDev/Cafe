import 'package:flutter/material.dart';

import '../local/app_bootstrap.dart';
import '../services/supabase_service.dart';
import 'shell_notifications.dart';

/// Thin warning shown above the app content while the database is missing
/// columns the app tried to save ([SupabaseService.schemaWarnings] in Cloud
/// mode, or `activeLocalDb.unknownColumns` / `schemaOutdated` in Local mode).
///
/// It exists so data is never dropped silently: the screens keep working, but
/// the admin is told the latest SQL still has to be run. Can be dismissed; it
/// comes back when a new missing column is found.
class SchemaWarningBanner extends StatefulWidget {
  const SchemaWarningBanner({super.key, required this.child});

  final Widget child;

  @override
  State<SchemaWarningBanner> createState() => _SchemaWarningBannerState();
}

class _SchemaWarningBannerState extends State<SchemaWarningBanner> {
  int _dismissedCount = 0;
  bool _dismissedOutdated = false;

  @override
  Widget build(BuildContext context) {
    final localDb = activeLocalDb;
    final listenable = localDb != null
        ? Listenable.merge([localDb.unknownColumns, localDb.schemaOutdated])
        : SupabaseService.schemaWarnings;

    return AnimatedBuilder(
      animation: listenable,
      builder: (context, child) {
        final isLocal = localDb != null;
        final missing = isLocal
            ? localDb.unknownColumns.value
            : SupabaseService.schemaWarnings.value;
        final isOutdated = isLocal && localDb.schemaOutdated.value;
        if (!isOutdated && _dismissedOutdated) {
          _dismissedOutdated = false;
        }
        if (missing.isEmpty && _dismissedCount != 0) {
          _dismissedCount = 0;
        }
        final show =
            missing.length > _dismissedCount || (isOutdated && !_dismissedOutdated);
        return Column(
          children: [
            if (show)
              _Banner(
                missing: missing,
                isLocal: isLocal,
                onUpdateNow: isLocal
                    ? () => const OpenLocalSchemaUpdateNotification()
                        .dispatch(context)
                    : null,
                onDismiss: () => setState(() {
                  _dismissedCount = missing.length;
                  if (isOutdated) _dismissedOutdated = true;
                }),
              ),
            Expanded(child: child!),
          ],
        );
      },
      child: widget.child,
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.missing,
    required this.isLocal,
    required this.onDismiss,
    this.onUpdateNow,
  });

  final Set<String> missing;
  final bool isLocal;
  final VoidCallback onDismiss;
  final VoidCallback? onUpdateNow;

  @override
  Widget build(BuildContext context) {
    final names = (missing.toList()..sort()).join(', ');
    final message = isLocal
        ? (missing.isNotEmpty
            ? 'Local database update needed — some new fields are not being '
                'saved ($names).'
            : 'Local database update needed — tables are on an older version.')
        : 'Database update needed — some new details are not being '
            'saved ($names). Run the latest SQL in Supabase.';
    return Material(
      color: const Color(0xFFFEF3C7),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              const Icon(
                Icons.storage_rounded,
                size: 18,
                color: Color(0xFF78350F),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF78350F),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (onUpdateNow != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onUpdateNow,
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFF78350F),
                    foregroundColor: const Color(0xFFFFFBEB),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: const Text('Update now'),
                ),
              ],
              IconButton(
                tooltip: 'Dismiss',
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: Color(0xFF78350F),
                ),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
