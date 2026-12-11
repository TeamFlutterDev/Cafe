import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/local/onboarding_store.dart';
import '../../providers/providers.dart';
import '../printing/printing_providers.dart';

/// Guide choices for one signed-in session. The signed-in shell keeps this
/// alive, so signing out resets it.
@immutable
class OnboardingSession {
  const OnboardingSession({
    this.loaded = false,
    this.fresh = false,
    this.companyDone = false,
    this.eligible,
    this.dismissed = false,
    this.minimized = false,
  });

  final bool loaded;
  final bool fresh;
  final bool companyDone;

  /// Decided once, when the menu first loads. Finishing setup during the
  /// session does not change it, so the "ready" state stays visible.
  final bool? eligible;
  final bool dismissed;
  final bool minimized;

  OnboardingSession copyWith({
    bool? loaded,
    bool? fresh,
    bool? companyDone,
    bool? eligible,
    bool? dismissed,
    bool? minimized,
  }) => OnboardingSession(
    loaded: loaded ?? this.loaded,
    fresh: fresh ?? this.fresh,
    companyDone: companyDone ?? this.companyDone,
    eligible: eligible ?? this.eligible,
    dismissed: dismissed ?? this.dismissed,
    minimized: minimized ?? this.minimized,
  );
}

class OnboardingSessionNotifier extends Notifier<OnboardingSession> {
  OnboardingSessionNotifier(this.companyId);

  final String companyId;

  @override
  OnboardingSession build() {
    void reload() => unawaited(_loadFlags());
    OnboardingStore.changes.addListener(reload);
    ref.onDispose(() => OnboardingStore.changes.removeListener(reload));
    ref.listen(allItemsProvider(companyId), (_, _) => _decideEligibility());
    reload();
    return const OnboardingSession();
  }

  Future<void> _loadFlags() async {
    final fresh = await OnboardingStore.isFreshGuideEligible(companyId);
    final done = await OnboardingStore.isCompanyProfileCompleted(companyId);
    if (!ref.mounted) return;
    state = state.copyWith(loaded: true, fresh: fresh, companyDone: done);
    _decideEligibility();
  }

  void _decideEligibility() {
    if (!state.loaded || state.eligible != null) return;
    final items = ref.read(allItemsProvider(companyId)).value;
    if (items == null) return;
    // A cafe that already sells is only guided right after a fresh setup, and
    // only until its company profile is saved.
    final finished = items.isNotEmpty && (!state.fresh || state.companyDone);
    state = state.copyWith(eligible: !finished);
  }

  void dismiss() => state = state.copyWith(dismissed: true);

  void setMinimized(bool value) => state = state.copyWith(minimized: value);
}

final onboardingSessionProvider = NotifierProvider.autoDispose
    .family<OnboardingSessionNotifier, OnboardingSession, String>(
      OnboardingSessionNotifier.new,
    );

/// Live progress of the four setup steps.
@immutable
class OnboardingGuide {
  const OnboardingGuide({
    required this.companyName,
    required this.companyDone,
    required this.itemCount,
    required this.tableCount,
    required this.hasStaff,
    required this.teamDone,
    required this.minimized,
  });

  static const totalSteps = 4;

  final String companyName;
  final bool companyDone;
  final int itemCount;
  final int tableCount;

  /// More than the first admin has a login.
  final bool hasStaff;
  final bool teamDone;
  final bool minimized;

  bool get itemsDone => itemCount > 0;
  bool get tablesDone => tableCount > 0;

  /// Enough to start billing.
  bool get ready => companyDone && itemsDone;

  int get completed =>
      [companyDone, itemsDone, tablesDone, teamDone].where((d) => d).length;

  int get percent => (completed * 100 / totalSteps).round();
}

/// Null when no guide should be shown.
final onboardingGuideProvider = Provider.autoDispose
    .family<OnboardingGuide?, String>((ref, companyId) {
      final session = ref.watch(onboardingSessionProvider(companyId));
      if (session.eligible != true || session.dismissed) return null;

      final items = ref.watch(allItemsProvider(companyId)).value;
      final tables = ref.watch(tablesProvider(companyId)).value;
      final users = ref.watch(companyUsersProvider(companyId)).value;
      final printers = ref.watch(printersProvider(companyId)).value;
      final company = ref.watch(companyProvider(companyId)).value;

      return OnboardingGuide(
        companyName: company?.companyName ?? 'Your cafe',
        companyDone: session.companyDone,
        itemCount: items?.length ?? 0,
        tableCount: tables?.length ?? 0,
        hasStaff: (users?.length ?? 0) > 1,
        teamDone: (users?.length ?? 0) > 1 || (printers?.isNotEmpty ?? false),
        minimized: session.minimized,
      );
    });
