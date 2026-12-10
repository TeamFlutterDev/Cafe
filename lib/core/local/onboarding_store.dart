import 'package:shared_preferences/shared_preferences.dart';

/// Persists first-time onboarding state across Local Storage setup, Login,
/// first-login 15s product promo, and the post-login workspace setup guide.
class OnboardingStore {
  OnboardingStore._();

  static const _kPromoPendingPrefix = 'onboarding_promo_pending_';
  static const _kPromoSeenPrefix = 'onboarding_promo_seen_';
  static const _kGuideDismissedPrefix = 'onboarding_guide_dismissed_';
  static const _kCompanyCompletedPrefix = 'onboarding_company_done_';
  static const _kFreshEligiblePrefix = 'onboarding_fresh_eligible_';

  /// Marks [companyId] as freshly created so the first admin login after
  /// fresh DB setup plays the 15-second Product Promo once.
  static Future<void> markFreshSetup(String companyId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_kFreshEligiblePrefix$companyId', true);
    await prefs.setBool('$_kPromoPendingPrefix$companyId', true);
    await prefs.setBool('$_kPromoSeenPrefix$companyId', false);
    await prefs.setBool('$_kGuideDismissedPrefix$companyId', false);
    await prefs.setBool('$_kCompanyCompletedPrefix$companyId', false);
  }

  /// Marks [companyId] as an existing restaurant (no first-login promo popup
  /// and no unprompted onboarding banner when items already exist).
  static Future<void> markExistingSetup(String companyId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_kFreshEligiblePrefix$companyId', false);
    await prefs.setBool('$_kPromoPendingPrefix$companyId', false);
  }

  static Future<bool> isFreshGuideEligible(String companyId) async {
    if (companyId.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('$_kFreshEligiblePrefix$companyId') ?? false;
  }

  /// Returns `true` once on the first admin login after a fresh setup, and
  /// consumes the pending flag so logout/re-login never replays it unprompted.
  static Future<bool> consumeFirstLoginPromoIfNeeded({
    required String companyId,
    required bool isAdmin,
  }) async {
    if (!isAdmin || companyId.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    final pending = prefs.getBool('$_kPromoPendingPrefix$companyId') ?? false;
    final seen = prefs.getBool('$_kPromoSeenPrefix$companyId') ?? false;
    if (!pending || seen) return false;
    await prefs.setBool('$_kPromoPendingPrefix$companyId', false);
    await prefs.setBool('$_kPromoSeenPrefix$companyId', true);
    return true;
  }

  static Future<bool> isGuideDismissed(String companyId) async {
    if (companyId.isEmpty) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('$_kGuideDismissedPrefix$companyId') ?? false;
  }

  static Future<void> setGuideDismissed(String companyId, bool dismissed) async {
    if (companyId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_kGuideDismissedPrefix$companyId', dismissed);
  }

  static Future<bool> isCompanyProfileCompleted(String companyId) async {
    if (companyId.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('$_kCompanyCompletedPrefix$companyId') ?? false;
  }

  static Future<void> markCompanyProfileCompleted(String companyId) async {
    if (companyId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_kCompanyCompletedPrefix$companyId', true);
  }
}
