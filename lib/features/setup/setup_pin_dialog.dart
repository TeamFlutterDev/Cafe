import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/local/app_mode.dart';
import '../../core/theme/app_colors.dart';

/// Prompts for our team's setup PIN. Returns true when verified, false/null
/// when cancelled.
Future<bool> showSetupPinDialog(
  BuildContext context, {
  String title = 'Setup PIN',
  String subtitle = 'Enter the team setup PIN to change the server.',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SetupPinPad(
            title: title,
            subtitle: subtitle,
            cancelLabel: 'Cancel',
            onCancel: () => Navigator.of(ctx).pop(false),
            onVerified: () => Navigator.of(ctx).pop(true),
          ),
        ),
      ),
    ),
  );
  return ok ?? false;
}

/// Reusable PIN keypad that verifies [SetupPin] via tap or desktop keyboard.
class SetupPinPad extends StatefulWidget {
  const SetupPinPad({
    super.key,
    required this.onVerified,
    required this.onCancel,
    this.title = 'Setup PIN',
    this.subtitle = 'Only our team sets up a local server.',
    this.cancelLabel = 'Back',
  });

  final VoidCallback onVerified;
  final VoidCallback onCancel;
  final String title;
  final String subtitle;
  final String cancelLabel;

  @override
  State<SetupPinPad> createState() => _SetupPinPadState();
}

class _SetupPinPadState extends State<SetupPinPad> {
  final _focusNode = FocusNode();
  String _pin = '';
  String? _error;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _press(String d) {
    if (_pin.length >= 8) return;
    setState(() {
      _pin += d;
      _error = null;
    });
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  void _submit() {
    if (!SetupPin.isConfigured) {
      setState(
        () => _error =
            'This build has no setup PIN. Ask our team for a configured build.',
      );
      return;
    }
    if (SetupPin.verify(_pin)) {
      widget.onVerified();
    } else {
      setState(() {
        _pin = '';
        _error = 'That PIN is not right.';
      });
    }
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace) {
      _backspace();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      if (_pin.isNotEmpty) _submit();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      widget.onCancel();
      return KeyEventResult.handled;
    }
    final ch = event.character;
    if (ch != null && ch.length == 1 && ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57) {
      _press(ch);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.subtitle,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppColors.textWhiteMuted,
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: Text(
              _pin.isEmpty ? '—' : '•' * _pin.length,
              style: const TextStyle(fontSize: 32, letterSpacing: 8),
            ),
          ),
          if (_error != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.error.withValues(alpha: 0.5),
                ),
              ),
              child: Text(_error!),
            ),
          const SizedBox(height: 16),
          for (final row in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(
              children: [
                for (final d in row)
                  Expanded(
                    child: _PinKey(label: d, onTap: () => _press(d)),
                  ),
              ],
            ),
          Row(
            children: [
              Expanded(
                child: _PinKey(
                  icon: Icons.backspace_outlined,
                  onTap: _backspace,
                ),
              ),
              Expanded(
                child: _PinKey(label: '0', onTap: () => _press('0')),
              ),
              Expanded(
                child: _PinKey(
                  icon: Icons.check,
                  onTap: _pin.isEmpty ? null : _submit,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: widget.onCancel,
            child: Text(widget.cancelLabel),
          ),
        ],
      ),
    );
  }
}

class _PinKey extends StatelessWidget {
  const _PinKey({this.label, this.icon, required this.onTap});
  final String? label;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(4),
    child: SizedBox(
      height: 56,
      child: FilledButton.tonal(
        onPressed: onTap,
        child: icon != null
            ? Icon(icon)
            : Text(label!, style: const TextStyle(fontSize: 22)),
      ),
    ),
  );
}
