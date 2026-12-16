import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../local/local_db.dart';
import 'package:cafe/core/widgets/money_text.dart';

// ─── Error Types ──────────────────────────────────────────────────────────────

enum ApiErrorType { network, timeout, serverError, clientError, unknown }

class ApiException implements Exception {
  final ApiErrorType type;
  final String message;
  final String? code;

  ApiException(this.type, this.message, {this.code});

  String get userMessage {
    switch (type) {
      case ApiErrorType.network:
        return message.isNotEmpty
            ? message
            : 'No internet. Check your connection and retry.';
      case ApiErrorType.timeout:
        return message.isNotEmpty
            ? message
            : 'Request timed out. Please try again.';
      case ApiErrorType.serverError:
        return 'Server error (${code ?? '500'}). Try again in a moment.';
      case ApiErrorType.clientError:
        return message.isNotEmpty ? message : 'Invalid request. Please check inputs.';
      case ApiErrorType.unknown:
        return 'Something went wrong. Please try again.';
    }
  }

  IconData get icon {
    switch (type) {
      case ApiErrorType.network:
        return Icons.wifi_off_rounded;
      case ApiErrorType.timeout:
        return Icons.timer_off_rounded;
      case ApiErrorType.serverError:
        return Icons.dns_rounded;
      case ApiErrorType.clientError:
        return Icons.warning_amber_rounded;
      case ApiErrorType.unknown:
        return Icons.error_outline_rounded;
    }
  }

  bool get isRetryable =>
      type == ApiErrorType.network ||
      type == ApiErrorType.timeout ||
      type == ApiErrorType.serverError;
}

// ─── Classifier ───────────────────────────────────────────────────────────────

/// The plain-language message for any error thrown by a backend call.
String friendlyApiError(Object e) => _classify(e).userMessage;

ApiException _classify(Object e) {
  if (e is ApiException) return e;
  if (e is LocalDbException) {
    final lower = e.message.toLowerCase();
    if (lower.contains('reach') || lower.contains('connect')) {
      return ApiException(ApiErrorType.network, e.message);
    }
    if (lower.contains('answer in time') || lower.contains('timed out')) {
      return ApiException(ApiErrorType.timeout, e.message);
    }
    return ApiException(ApiErrorType.clientError, e.message);
  }
  if (e is UnsupportedError) {
    return ApiException(
      ApiErrorType.clientError,
      e.message ?? 'This feature is not available in Local mode yet.',
    );
  }
  if (e is SocketException) {
    return ApiException(ApiErrorType.network, e.message);
  }
  if (e is TimeoutException) {
    return ApiException(ApiErrorType.timeout, 'Request timed out');
  }
  if (e is PostgrestException) {
    final code = e.code ?? '';
    // HTTP 5xx or Postgres server-side errors (P0001 = raise exception, others)
    if (code.startsWith('5') || code == 'P0001' || code.isEmpty && e.message.contains('500')) {
      return ApiException(ApiErrorType.serverError, e.message, code: code);
    }
    // Unique violation, FK violation → client error
    return ApiException(ApiErrorType.clientError, _pgMessage(e.message, code), code: code);
  }
  if (e is AuthException) {
    return ApiException(ApiErrorType.clientError, e.message);
  }
  final msg = e.toString();
  // Catch network-style strings from the HTTP layer (including Flutter web's
  // BrowserClient which throws ClientException for CORS/network failures).
  if (msg.contains('SocketException') ||
      msg.contains('Connection refused') ||
      msg.contains('Network is unreachable') ||
      msg.contains('XMLHttpRequest error') ||
      msg.contains('ClientException')) {
    return ApiException(ApiErrorType.network, msg);
  }
  if (msg.contains('TimeoutException')) {
    return ApiException(ApiErrorType.timeout, 'Request timed out');
  }
  return ApiException(ApiErrorType.unknown, msg);
}

String _pgMessage(String msg, String code) {
  // Map common Postgres codes to readable messages
  switch (code) {
    case '23505': return 'Duplicate entry. This record already exists.';
    case '23503': return 'Cannot complete — a linked record is missing.';
    case '42501': return 'Permission denied.';
    default: return msg.isNotEmpty ? msg : 'Database error ($code)';
  }
}

// ─── Core Wrapper ─────────────────────────────────────────────────────────────

/// Wraps any async call with a typed timeout and classified error.
/// Default timeout is 15 s. Use 25 s for multi-step operations (KOT, bill).
Future<T> safeApiCall<T>(
  Future<T> Function() fn, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  try {
    return await fn().timeout(timeout);
  } catch (e) {
    throw _classify(e);
  }
}

// ─── UI Feedback ──────────────────────────────────────────────────────────────

class AppFeedback {
  static const _green = Color(0xFF22C55E);
  static const _red = Color(0xFFEF4444);
  static const _amber = Color(0xFFF59E0B);

  /// Green success toast (compact, top centre).
  static void success(BuildContext context, String message) =>
      _show(context, message, _green, Icons.check_circle_rounded);

  /// Amber warning toast.
  static void warn(BuildContext context, String message) =>
      _show(context, message, _amber, Icons.warning_amber_rounded);

  /// Red error toast with an optional RETRY action, classified for a friendly
  /// message.
  static void error(BuildContext context, Object e, {VoidCallback? onRetry}) {
    final err = e is ApiException ? e : _classify(e);
    _show(
      context,
      err.userMessage,
      _red,
      err.icon,
      onRetry: (err.isRetryable && onRetry != null) ? onRetry : null,
    );
  }

  /// Generic top toast. [isError] flips the colour/icon to the error style.
  static void toast(
    BuildContext context,
    String message, {
    bool isError = false,
    IconData? icon,
    VoidCallback? onRetry,
  }) {
    _show(
      context,
      message,
      isError ? _red : _green,
      icon ??
          (isError ? Icons.error_outline_rounded : Icons.check_circle_rounded),
      onRetry: onRetry,
    );
  }

  /// Top toast for an error object, classified into a friendly message.
  static void toastError(BuildContext context, Object e) {
    final err = e is ApiException ? e : _classify(e);
    _show(context, err.userMessage, _red, err.icon);
  }

  /// Inserts the top toast into the root overlay.
  static void _show(
    BuildContext context,
    String message,
    Color color,
    IconData icon, {
    VoidCallback? onRetry,
  }) {
    if (!context.mounted) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _TopToast(
        message: message,
        color: color,
        icon: icon,
        onRetry: onRetry,
        onDismissed: () => entry.remove(),
      ),
    );
    overlay.insert(entry);
  }
}

/// A compact top-centre toast: a small card that drops in, holds, then fades
/// out. Inserted via [AppFeedback.toast] into the root overlay.
class _TopToast extends StatefulWidget {
  final String message;
  final Color color;
  final IconData icon;
  final VoidCallback onDismissed;
  final VoidCallback? onRetry;

  const _TopToast({
    required this.message,
    required this.color,
    required this.icon,
    required this.onDismissed,
    this.onRetry,
  });

  @override
  State<_TopToast> createState() => _TopToastState();
}

class _TopToastState extends State<_TopToast>
    with SingleTickerProviderStateMixin {
  static const double _maxWidth = 360;
  static const double _slotHeight = 76;

  /// Slots in use, so toasts shown together stack instead of overlapping.
  static final Set<int> _usedSlots = {};
  late final int _slot;

  late final AnimationController _controller;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  Timer? _timer;
  bool _dismissing = false;

  @override
  void initState() {
    super.initState();
    var slot = 0;
    while (_usedSlots.contains(slot)) {
      slot++;
    }
    _slot = slot;
    _usedSlots.add(slot);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 180),
    );
    final curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -0.5),
      end: Offset.zero,
    ).animate(curve);
    _fade = curve;
    _scale = Tween<double>(begin: 0.96, end: 1).animate(curve);
    _controller.forward();
    // Errors with a retry action linger a touch longer.
    _timer = Timer(
      Duration(milliseconds: widget.onRetry != null ? 4200 : 2400),
      _dismiss,
    );
  }

  Future<void> _dismiss() async {
    if (_dismissing) return;
    _dismissing = true;
    _timer?.cancel();
    if (mounted) await _controller.reverse();
    widget.onDismissed();
  }

  @override
  void dispose() {
    _usedSlots.remove(_slot);
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF222233) : Colors.white;
    final textColor = isDark ? const Color(0xFFF5F5F5) : const Color(0xFF1C1C1E);
    return Positioned(
      top: mq.padding.top + 16 + _slot * _slotHeight,
      left: 16,
      right: 16,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxWidth),
          child: SlideTransition(
            position: _slide,
            child: FadeTransition(
              opacity: _fade,
              child: ScaleTransition(
                scale: _scale,
                child: Material(
                  color: Colors.transparent,
                  child: GestureDetector(
                    onTap: _dismiss,
                    child: Container(
                      padding: EdgeInsets.fromLTRB(
                        8,
                        8,
                        widget.onRetry != null ? 6 : 14,
                        8,
                      ),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: widget.color.withValues(alpha: 0.28),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.35 : 0.10,
                            ),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: widget.color.withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              widget.icon,
                              color: widget.color,
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: MoneyText(
                              widget.message,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: textColor,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                height: 1.3,
                              ),
                            ),
                          ),
                          if (widget.onRetry != null) ...[
                            const SizedBox(width: 6),
                            TextButton(
                              onPressed: () {
                                widget.onRetry!();
                                _dismiss();
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: widget.color,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                textStyle: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                              child: const Text('Retry'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
