/// Checking an action before doing it, including the "Ask manager" approval.
/// These are app-side checks; the database does not enforce them.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/access.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../backend/backend.dart';
import '../utils/api_helper.dart';

/// Returns null when [username] may approve [key], otherwise why not.
typedef ApproverCheck =
    Future<String?> Function(String username, String password, String key);

final approverCheckProvider = Provider<ApproverCheck>(
  (ref) => (username, password, key) async {
    final companyId = ref.read(authStateProvider).value?.companyId;
    if (companyId == null) return 'Sign in again.';
    final row = await safeApiCall(
      () => Backend.verifyPassword(
        companyId: companyId,
        username: username,
        password: password,
      ),
      timeout: const Duration(seconds: 15),
    );
    if (row == null) return 'Wrong username or password.';
    final approver = UserProfile.fromJson(row);
    final access = await safeApiCall(
      () => loadAccess(approver),
      timeout: const Duration(seconds: 15),
    );
    return access.allows(key) ? null : 'This user cannot approve this.';
  },
);

/// True when the signed-in user may do [key] now: allowed, or a manager just
/// approved it. Refusals explain themselves.
Future<bool> ensureAccess(BuildContext context, String key) async {
  final access = ProviderScope.containerOf(context).read(currentAccessProvider);
  switch (access.level(key)) {
    case AccessLevel.allow:
      return true;
    case AccessLevel.deny:
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            'You do not have access: ${accessAction(key)?.label ?? key}.',
          ),
        ),
      );
      return false;
    case AccessLevel.ask:
      final approved = await showDialog<bool>(
        context: context,
        builder: (_) => _ApprovalDialog(action: key),
      );
      return approved ?? false;
  }
}

class _ApprovalDialog extends ConsumerStatefulWidget {
  const _ApprovalDialog({required this.action});
  final String action;

  @override
  ConsumerState<_ApprovalDialog> createState() => _ApprovalDialogState();
}

class _ApprovalDialogState extends ConsumerState<_ApprovalDialog> {
  final _user = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _approve() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      error = await ref.read(approverCheckProvider)(
        _user.text.trim(),
        _password.text,
        widget.action,
      );
    } catch (e) {
      error = friendlyApiError(e);
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Manager approval'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(accessAction(widget.action)?.label ?? widget.action),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('approve-user'),
            controller: _user,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Manager username'),
          ),
          TextField(
            key: const ValueKey('approve-pass'),
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password'),
            onSubmitted: (_) => _approve(),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy ? null : _approve,
        child: _busy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Text('Approve'),
      ),
    ],
  );
}
