import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'cash_counter_models.dart';

/// Persists Cash Counter operational UI state (held tables, individual pulled
/// running covers, takeaway pickup queue, and cross-table merge labels) per
/// company in [SharedPreferences] so it works identically across local, REST,
/// offline, and Supabase modes without altering existing SQL schemas.
class CashCounterLocalState {
  const CashCounterLocalState({
    this.heldSessionKeys = const {},
    this.pulledCoverIds = const {},
    this.takeaways = const [],
    this.nextTokenSeq = 1,
    this.mergedBillTags = const {},
    this.compOrVoidTags = const {},
  });

  final Set<String> heldSessionKeys;
  final Set<String> pulledCoverIds;
  final List<TakeawayOrderTicket> takeaways;
  final int nextTokenSeq;
  final Map<String, String> mergedBillTags; // billId -> "T-01·C1 + T-04·C2"
  final Map<String, String> compOrVoidTags; // billId -> "COMP" | "VOID"
}

class CashCounterStore {
  CashCounterStore._();

  static String _key(String companyId) => 'cash_counter_state_v1_$companyId';

  static Future<CashCounterLocalState> load(String companyId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(companyId));
    if (raw == null || raw.isEmpty) {
      return const CashCounterLocalState();
    }
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return const CashCounterLocalState();
      final held = <String>{
        for (final v in (map['held'] as List<dynamic>? ?? const []))
          v.toString(),
      };
      final pulled = <String>{
        for (final v in (map['pulled_covers'] as List<dynamic>? ?? const []))
          v.toString(),
      };
      final takeaways = <TakeawayOrderTicket>[
        for (final item in (map['takeaways'] as List<dynamic>? ?? const []))
          if (item is Map<String, dynamic>) TakeawayOrderTicket.fromJson(item),
      ];
      final merged = <String, String>{
        for (final e
            in (map['merged_tags'] as Map<String, dynamic>? ?? const {})
                .entries)
          e.key: e.value.toString(),
      };
      final compVoid = <String, String>{
        for (final e
            in (map['comp_void'] as Map<String, dynamic>? ?? const {}).entries)
          e.key: e.value.toString(),
      };
      return CashCounterLocalState(
        heldSessionKeys: held,
        pulledCoverIds: pulled,
        takeaways: takeaways,
        nextTokenSeq: (map['next_token_seq'] as num?)?.toInt() ?? 1,
        mergedBillTags: merged,
        compOrVoidTags: compVoid,
      );
    } catch (_) {
      return const CashCounterLocalState();
    }
  }

  static Future<void> save(
    String companyId,
    CashCounterLocalState state,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode({
      'held': state.heldSessionKeys.toList(),
      'pulled_covers': state.pulledCoverIds.toList(),
      'takeaways': [for (final t in state.takeaways) t.toJson()],
      'next_token_seq': state.nextTokenSeq,
      'merged_tags': state.mergedBillTags,
      'comp_void': state.compOrVoidTags,
    });
    await prefs.setString(_key(companyId), payload);
  }
}
