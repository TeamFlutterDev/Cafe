import 'package:flutter/material.dart';

import '../services/supabase_service.dart';

/// Thin warning shown above the app content while the database is missing
/// columns the app tried to save ([SupabaseService.schemaWarnings]).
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

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: SupabaseService.schemaWarnings,
      builder: (context, missing, child) {
        final show = missing.length > _dismissedCount;
        return Column(
          children: [
            if (show)
              _Banner(
                missing: missing,
                onDismiss: () =>
                    setState(() => _dismissedCount = missing.length),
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
  const _Banner({required this.missing, required this.onDismiss});

  final Set<String> missing;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final names = (missing.toList()..sort()).join(', ');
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
                  'Database update needed — some new details are not being '
                  'saved ($names). Run the latest SQL in Supabase.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF78350F),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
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
