/// Role detection and adaptive server connectivity monitor for Local mode.
///
/// - **Main System** (loopback or matching a local network interface on
///   desktop): retains existing offline-first behavior.
/// - **Remote IP Device** (mobiles / secondary systems connecting over LAN IP):
///   enforces live server connectivity with a lightweight adaptive heartbeat
///   (5s while connected, 2s while disconnected, paused in background) and
///   never stores transactions locally when offline.
library;

import 'dart:async';
import 'dart:io' show NetworkInterface, Platform, Socket;

import 'package:flutter/foundation.dart';

import 'local_db.dart';

typedef ServerSocketProbe = Future<bool> Function(
  String host,
  int port,
  Duration timeout,
);

/// Distinguishes the Main Server PC from other IP-connecting devices.
class LocalServerRole {
  LocalServerRole._();

  /// True for `localhost`, `127.x.x.x`, and IPv6 `::1`.
  static bool isLoopbackHost(String host) {
    var normalized = host.trim().toLowerCase();
    if (normalized.startsWith('[') && normalized.endsWith(']')) {
      normalized = normalized.substring(1, normalized.length - 1);
    }
    return normalized == 'localhost' ||
        normalized == '::1' ||
        normalized == '127.0.0.1' ||
        normalized.startsWith('127.');
  }

  /// True when [host] points to this very machine (Main System).
  ///
  /// Loopback addresses are always Main System. On desktop platforms, an IP
  /// matching one of this machine's own network interfaces is also treated as
  /// Main System so entering the PC's LAN IP locally still works.
  static Future<bool> isMainServerHost(
    String host, {
    bool? isDesktopOverride,
    Future<List<String>> Function()? localAddressesProvider,
  }) async {
    if (isLoopbackHost(host)) return true;
    final isDesktop =
        isDesktopOverride ??
        (!kIsWeb &&
            (Platform.isWindows || Platform.isMacOS || Platform.isLinux));
    if (!isDesktop) return false;

    var normalized = host.trim().toLowerCase();
    if (normalized.startsWith('[') && normalized.endsWith(']')) {
      normalized = normalized.substring(1, normalized.length - 1);
    }
    if (normalized.isEmpty) return false;

    try {
      final addrs =
          await (localAddressesProvider ?? _defaultLocalAddresses)();
      for (final addr in addrs) {
        if (addr.trim().toLowerCase() == normalized) return true;
      }
    } on Object {
      // If interface enumeration fails, fall back to strict remote handling.
    }
    return false;
  }

  static Future<List<String>> _defaultLocalAddresses() async {
    final interfaces = await NetworkInterface.list(includeLoopback: true);
    return [
      for (final iface in interfaces)
        for (final addr in iface.addresses) addr.address,
    ];
  }
}

/// Adaptive TCP reachability monitor for remote IP terminals in Local mode.
class LocalServerMonitor {
  LocalServerMonitor({
    required this.host,
    required this.port,
    this.connectedInterval = const Duration(seconds: 5),
    this.disconnectedInterval = const Duration(seconds: 2),
    this.probeTimeout = const Duration(milliseconds: 1800),
    this.staleVerifyThreshold = const Duration(milliseconds: 1500),
    ServerSocketProbe? probe,
    bool initialConnected = true,
  }) : _probe = probe ?? _defaultTcpProbe,
       connected = ValueNotifier<bool>(initialConnected);

  final String host;
  final int port;
  final Duration connectedInterval;
  final Duration disconnectedInterval;
  final Duration probeTimeout;
  final Duration staleVerifyThreshold;
  final ServerSocketProbe _probe;

  /// Whether the main MySQL server is currently reachable.
  final ValueNotifier<bool> connected;

  /// True while a manual/triggered reachability probe is running.
  final ValueNotifier<bool> checking = ValueNotifier<bool>(false);

  /// Increments every time the server transitions from disconnected → connected.
  final ValueNotifier<int> reconnectVersion = ValueNotifier<int>(0);

  /// Latest connection error message when disconnected, or null when healthy.
  final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);

  Timer? _timer;
  Future<bool>? _inflight;
  DateTime? _lastConfirmedAt;
  bool _started = false;
  bool _paused = false;
  bool _disposed = false;

  bool get isConnected => connected.value;
  DateTime? get lastConfirmedAt => _lastConfirmedAt;

  String get disconnectedMessage =>
      "Can't reach the main server ($host:$port). "
      'Connect to restaurant Wi-Fi and try again.';

  static Future<bool> _defaultTcpProbe(
    String host,
    int port,
    Duration timeout,
  ) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      socket.destroy();
      return true;
    } on Object {
      socket?.destroy();
      return false;
    }
  }

  /// Starts periodic monitoring (5s when connected, 2s when disconnected).
  void start() {
    if (_disposed) return;
    _started = true;
    _paused = false;
    _scheduleNext();
  }

  /// Pauses periodic background probes (e.g. when mobile app is backgrounded).
  void pause() {
    _paused = true;
    _timer?.cancel();
    _timer = null;
  }

  /// Resumes monitoring and probes immediately (e.g. on app foreground resume).
  void resume() {
    if (_disposed) return;
    _started = true;
    _paused = false;
    unawaited(checkNow());
  }

  void _scheduleNext() {
    _timer?.cancel();
    if (_disposed || _paused || !_started) return;
    final delay = connected.value ? connectedInterval : disconnectedInterval;
    _timer = Timer(delay, () {
      if (_disposed || _paused || !_started) return;
      unawaited(checkNow());
    });
  }

  /// Records a successful live server operation and resets the idle timer.
  void noteServerActivity() {
    if (_disposed) return;
    _lastConfirmedAt = DateTime.now().toUtc();
    final wasDisconnected = !connected.value;
    if (wasDisconnected) {
      connected.value = true;
      reconnectVersion.value++;
    }
    if (lastError.value != null) {
      lastError.value = null;
    }
    _scheduleNext();
  }

  /// Immediately marks the server unreachable and switches to fast retry polling.
  void markDisconnected([String? error]) {
    if (_disposed) return;
    _lastConfirmedAt = null;
    if (connected.value) {
      connected.value = false;
    }
    lastError.value = (error != null && error.trim().isNotEmpty)
        ? error.trim()
        : disconnectedMessage;
    _scheduleNext();
  }

  /// Runs a fast reachability check against `host:port` and updates [connected].
  Future<bool> checkNow() {
    if (_disposed) return Future.value(false);
    final inflight = _inflight;
    if (inflight != null) return inflight;

    final future = _runProbe().whenComplete(() {
      _inflight = null;
      if (!_disposed) checking.value = false;
    });
    _inflight = future;
    // Deferred: providers can call this while widgets are building, and
    // notifying listeners synchronously would throw "setState() during build".
    scheduleMicrotask(() {
      if (!_disposed && _inflight != null) checking.value = true;
    });
    return future;
  }

  Future<bool> _runProbe() async {
    var ok = false;
    try {
      ok = await _probe(host, port, probeTimeout);
    } on Object {
      ok = false;
    }
    if (_disposed) return ok;
    if (ok) {
      noteServerActivity();
    } else {
      markDisconnected(disconnectedMessage);
    }
    return ok;
  }

  /// Verifies live connectivity before allowing a remote operation.
  ///
  /// Throws [LocalDbException] when the server cannot be reached so callers
  /// abort cleanly without storing anything locally.
  Future<void> ensureConnected({bool verifyIfStale = true}) async {
    if (_disposed) {
      throw LocalDbException(disconnectedMessage);
    }
    final lastOk = _lastConfirmedAt;
    final isFresh =
        connected.value &&
        lastOk != null &&
        DateTime.now().toUtc().difference(lastOk) <= staleVerifyThreshold;
    if (isFresh) return;

    if (!verifyIfStale && connected.value) return;

    final ok = await checkNow();
    if (!ok) {
      throw LocalDbException(disconnectedMessage);
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    connected.dispose();
    checking.dispose();
    reconnectVersion.dispose();
    lastError.dispose();
  }
}
