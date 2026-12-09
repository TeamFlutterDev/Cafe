import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/api_helper.dart';
import '../print_queue.dart';
import '../printing_providers.dart';

/// Shown above the app while KOTs or bills are waiting for a printer that was
/// off or out of range. They are kept and retried automatically; the cashier
/// can also retry now or give up on them.
class PrintQueueBanner extends ConsumerStatefulWidget {
  const PrintQueueBanner({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PrintQueueBanner> createState() => _PrintQueueBannerState();
}

class _PrintQueueBannerState extends ConsumerState<PrintQueueBanner> {
  bool _retrying = false;
  bool _discarding = false;

  Future<void> _retry() async {
    if (_retrying || _discarding) return;
    setState(() => _retrying = true);
    try {
      final service = ref.read(printServiceProvider);
      final sent = await service.retryPending().timeout(const Duration(seconds: 25));
      if (!mounted) return;
      if (sent > 0) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('$sent waiting slip(s) printed')),
        );
      }
    } catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  Future<void> _confirmDiscard() async {
    if (_discarding || _retrying) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard waiting slips?'),
        content: const Text(
          'They will not be printed. Do this only if the order was already '
          'handled another way.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _discarding = true);
    try {
      await ref.read(printServiceProvider).discardAll();
    } catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _discarding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(printServiceProvider);
    return ValueListenableBuilder<List<PrintJob>>(
      valueListenable: service.pending,
      builder: (context, jobs, child) => Column(
        children: [
          if (jobs.isNotEmpty)
            _Banner(
              jobs: jobs,
              retrying: _retrying,
              discarding: _discarding,
              onRetry: _retry,
              onDiscard: _confirmDiscard,
            ),
          Expanded(child: child!),
        ],
      ),
      child: widget.child,
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.jobs,
    required this.retrying,
    required this.discarding,
    required this.onRetry,
    required this.onDiscard,
  });

  final List<PrintJob> jobs;
  final bool retrying;
  final bool discarding;
  final VoidCallback onRetry;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final printers = {for (final j in jobs) j.printer.name}.toList()..sort();
    final busy = retrying || discarding;
    return Material(
      color: const Color(0xFFFEE2E2),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
          child: Row(
            children: [
              const Icon(Icons.print_disabled_rounded, size: 18, color: Color(0xFF7F1D1D)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${jobs.length} slip${jobs.length == 1 ? '' : 's'} waiting — '
                  '${printers.join(', ')} can’t be reached. They print '
                  'automatically when it is back.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF7F1D1D),
                  ),
                ),
              ),
              TextButton(
                onPressed: busy ? null : onRetry,
                child: retrying
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Retry now'),
              ),
              TextButton(
                onPressed: busy ? null : onDiscard,
                child: const Text('Discard'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
