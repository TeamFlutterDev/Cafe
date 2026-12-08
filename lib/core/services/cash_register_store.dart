import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/cash_register.dart';

/// Persists Cash Register sessions and roll-out settings per company in
/// [SharedPreferences] so the flow works identically in local, online, and
/// offline modes without touching existing billing or inventory SQL schemas.
class CashRegisterStore {
  CashRegisterStore._();

  static String _sessionsKey(String companyId) =>
      'cash_register_sessions_v1_$companyId';
  static String _strictKey(String companyId) =>
      'cash_register_strict_v1_$companyId';

  static Future<({List<CashRegisterSession> sessions, bool strictMode})> load(
    String companyId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final strict = prefs.getBool(_strictKey(companyId)) ?? false;
    final raw = prefs.getString(_sessionsKey(companyId));
    if (raw == null || raw.isEmpty) {
      return (sessions: const <CashRegisterSession>[], strictMode: strict);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return (sessions: const <CashRegisterSession>[], strictMode: strict);
      }
      final list = <CashRegisterSession>[
        for (final item in decoded)
          if (item is Map<String, dynamic>) CashRegisterSession.fromJson(item),
      ]..sort((a, b) => b.openedAt.compareTo(a.openedAt));
      return (sessions: list, strictMode: strict);
    } catch (_) {
      return (sessions: const <CashRegisterSession>[], strictMode: strict);
    }
  }

  static Future<void> saveSessions(
    String companyId,
    List<CashRegisterSession> sessions,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode([for (final s in sessions) s.toJson()]);
    await prefs.setString(_sessionsKey(companyId), encoded);
  }

  static Future<void> saveStrictMode(String companyId, bool strictMode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_strictKey(companyId), strictMode);
  }
}
