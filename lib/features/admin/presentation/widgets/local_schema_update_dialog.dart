import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/local/local_db.dart';
import '../../../../core/local/local_setup.dart';
import 'admin_ui.dart';

/// In-place dialog for upgrading the active local MySQL schema from Settings
/// without signing out or re-configuring the server/device.
class LocalSchemaUpdateDialog extends StatefulWidget {
  const LocalSchemaUpdateDialog({
    super.key,
    required this.currentConfig,
    required this.status,
    required this.onApply,
  });

  final LocalDbConfig currentConfig;
  final LocalSchemaStatus status;
  final Future<LocalSchemaStatus> Function(LocalDbConfig? adminOverride) onApply;

  static Future<LocalSchemaStatus?> show(
    BuildContext context, {
    required LocalDbConfig currentConfig,
    required LocalSchemaStatus status,
    required Future<LocalSchemaStatus> Function(LocalDbConfig? adminOverride)
        onApply,
  }) => showDialog<LocalSchemaStatus>(
    context: context,
    barrierDismissible: false,
    builder: (_) => LocalSchemaUpdateDialog(
      currentConfig: currentConfig,
      status: status,
      onApply: onApply,
    ),
  );

  @override
  State<LocalSchemaUpdateDialog> createState() =>
      _LocalSchemaUpdateDialogState();
}

class _LocalSchemaUpdateDialogState extends State<LocalSchemaUpdateDialog> {
  final _userCtrl = TextEditingController(text: 'root');
  final _passCtrl = TextEditingController();
  late bool _needsAdminCreds = !widget.status.canAlterInPlace;
  bool _running = false;
  bool _obscurePassword = true;
  String? _error;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_running) return;
    LocalDbConfig? adminOverride;
    if (_needsAdminCreds) {
      final user = _userCtrl.text.trim();
      if (user.isEmpty) {
        setState(() => _error = 'Enter a MySQL admin user name (e.g. root).');
        return;
      }
      adminOverride = widget.currentConfig.copyWith(
        user: user,
        password: _passCtrl.text,
      );
    }

    setState(() {
      _running = true;
      _error = null;
    });

    try {
      final updated = await widget.onApply(adminOverride);
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } catch (e) {
      if (!mounted) return;
      if (!_needsAdminCreds && LocalSetup.isSchemaPrivilegeError(e)) {
        setState(() {
          _running = false;
          _needsAdminCreds = true;
          _error =
              'The daily app user (${widget.currentConfig.user}) cannot alter '
              'tables. Enter a MySQL account with ALTER / CREATE privileges '
              '(such as root) to finish the update.';
        });
        return;
      }
      setState(() {
        _running = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final cfg = widget.currentConfig;
    final st = widget.status;
    final missingList = (st.unknownColumns.toList()..sort());

    return AlertDialog(
      backgroundColor: t.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: t.accentTint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.system_update_alt_rounded,
              size: 20,
              color: t.accentText,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Update local database tables',
                  style: adminHeadingStyle(t, size: 17),
                ),
                Text(
                  'Schema v${st.installedVersion} → v${st.requiredVersion}',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: t.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: t.subtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Target server · ${cfg.host}:${cfg.port} / ${cfg.database}',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: t.text,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Updates tables in place. Your server setup, restaurant, '
                      'and device code stay untouched.',
                      style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                    ),
                  ],
                ),
              ),
              if (missingList.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: t.accentTint,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: t.accentText.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Text(
                    'Missing fields detected: ${missingList.join(', ')}',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: t.accentText,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              if (_needsAdminCreds) ...[
                Text(
                  'The app connects daily as "${cfg.user}", which cannot alter '
                  'tables. Enter a MySQL admin account for this update only — '
                  'it is never saved.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    height: 1.4,
                    color: t.muted,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: AdminField(
                        label: 'MySQL admin user',
                        child: TextField(
                          controller: _userCtrl,
                          enabled: !_running,
                          style: GoogleFonts.inter(fontSize: 14, color: t.text),
                          decoration: adminInputDecoration(t, hint: 'root'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: AdminField(
                        label: 'MySQL password',
                        child: TextField(
                          controller: _passCtrl,
                          enabled: !_running,
                          obscureText: _obscurePassword,
                          onSubmitted: (_) => _submit(),
                          style: GoogleFonts.inter(fontSize: 14, color: t.text),
                          decoration: adminInputDecoration(t).copyWith(
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword
                                  ? 'Show password'
                                  : 'Hide password',
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 18,
                                color: t.muted,
                              ),
                              onPressed: _running
                                  ? null
                                  : () => setState(
                                      () => _obscurePassword = !_obscurePassword,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ] else
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AdminTokens.success.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AdminTokens.success.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.verified_user_outlined,
                        size: 18,
                        color: AdminTokens.success,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Connected user "${cfg.user}" has ALTER / CREATE '
                          'privileges. Ready to update immediately.',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: t.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AdminTokens.danger.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AdminTokens.danger.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    _error!,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AdminTokens.danger,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        AdminButton(
          label: 'Cancel',
          onPressed: _running ? null : () => Navigator.of(context).pop(),
        ),
        AdminButton(
          label: 'Run update',
          primary: true,
          loading: _running,
          icon: Icons.system_update_alt_rounded,
          onPressed: _submit,
        ),
      ],
    );
  }
}
