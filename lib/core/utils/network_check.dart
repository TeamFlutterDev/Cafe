import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;

import '../local/app_bootstrap.dart';

/// `InternetAddress.lookup` is dart:io-only and throws `UnsupportedError` on
/// web, and in Local mode the restaurant's LAN may have no internet access at
/// all. On remote IP devices in Local mode (`activeLocalServerMonitor != null`),
/// this probes the main MySQL server directly; on the Main System itself it
/// returns true and leaves the online/offline signal to the request itself.
Future<bool> hasNetwork() async {
  if (kIsWeb) return true;
  final monitor = activeLocalServerMonitor;
  if (monitor != null) return monitor.checkNow();
  if (AppBootstrap.isLocalMode) return true;
  try {
    final result = await InternetAddress.lookup(
      'google.com',
    ).timeout(const Duration(seconds: 5));
    return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
  } catch (_) {
    return false;
  }
}
