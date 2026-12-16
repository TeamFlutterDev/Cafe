import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/backend/backend.dart';
import '../../models/company_settings.dart';
import '../../models/master_lists.dart';
import '../../providers/providers.dart';
import 'kot_routing.dart';
import 'print_coordinator.dart';
import 'print_layout_design.dart';
import 'print_models.dart';
import 'print_prefs.dart';
import 'print_service.dart';
import 'sample_receipts.dart';

/// Layout switches plus KOT routing, as saved for the restaurant.
class PrintSetup {
  const PrintSetup({
    this.flags = const PrintFlags(),
    this.routing = const KotRouting(),
  });

  final PrintFlags flags;
  final KotRouting routing;

  factory PrintSetup.fromRows(
    Map<String, dynamic>? config,
    List<Map<String, dynamic>> routes,
  ) => PrintSetup(
    flags: PrintFlags.fromJson(config),
    routing: KotRouting(
      mode: KotRouteMode.fromWire(config?['kot_route_mode'] as String?),
      defaultPrinterId: config?['default_kot_printer_id'] as String?,
      categoryPrinters: {
        for (final r in routes)
          if (r['category_key'] != null && r['printer_id'] != null)
            r['category_key'] as String: r['printer_id'] as String,
      },
    ),
  );
}

/// Printers of the restaurant. Empty until the Step 8 SQL is run.
final printersProvider = FutureProvider.family<List<PrinterConfig>, String>((
  ref,
  companyId,
) async {
  try {
    final rows = await Backend.getPrinters(companyId);
    final configs = <PrinterConfig>[];
    for (final r in rows) {
      final base = PrinterConfig.fromJson(r);
      final localLang = await PrintPrefs.getPrintLocalLanguage(base.id);
      configs.add(base.copyWith(printLocalLanguage: localLang));
    }
    configs.sort((a, b) {
      final byOrder = a.sortOrder.compareTo(b.sortOrder);
      return byOrder != 0
          ? byOrder
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return configs;
  } on Exception catch (e) {
    if (isMissingTableError(e)) return const [];
    rethrow;
  }
});

/// Layout switches and routing. Defaults until the Step 8 SQL is run.
final printSetupProvider = FutureProvider.family<PrintSetup, String>((
  ref,
  companyId,
) async {
  try {
    final results = await Future.wait([
      Backend.getPrintConfig(companyId),
      Backend.getPrinterRoutes(companyId),
      PrintPrefs.getShowLogo(companyId),
      PrintPrefs.getLayoutDesign(companyId),
    ]);
    final base = PrintSetup.fromRows(
      results[0] as Map<String, dynamic>?,
      results[1] as List<Map<String, dynamic>>,
    );
    return PrintSetup(
      flags: base.flags.copyWith(
        showLogo: results[2] as bool,
        design: results[3] as PrintLayoutDesign,
      ),
      routing: base.routing,
    );
  } on Exception catch (e) {
    if (isMissingTableError(e) || e.toString().contains('42703')) {
      return const PrintSetup();
    }
    rethrow;
  }
});

/// The one print service of the app: sends receipts and retries jobs whose
/// printer was off.
final printServiceProvider = Provider<PrintService>((ref) {
  final service = PrintService();
  service.init();
  service.startRetrying();
  ref.onDispose(service.dispose);
  return service;
});

/// Who is printing: the company details at the top of a bill, plus the GST
/// type, FSSAI number and UPI id from Settings.
class PrintIdentity {
  const PrintIdentity({required this.company, required this.gstType});
  final PrintCompany company;
  final GstType gstType;
}

final printIdentityProvider = FutureProvider.family<PrintIdentity, String>((
  ref,
  companyId,
) async {
  final row = await Backend.getCompany(companyId);
  final settings = await ref.watch(companySettingsProvider(companyId).future);
  String? clean(Object? v) {
    final s = (v as String?)?.trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  final address = [
    clean(row?['address']),
    clean(row?['city']),
  ].whereType<String>().join(', ');
  return PrintIdentity(
    company: PrintCompany(
      name: clean(row?['company_name']) ?? 'Restaurant',
      address: address.isEmpty ? null : address,
      phone: clean(row?['phone']),
      gstin: clean(row?['gstin']),
      fssai: settings.fssaiNo,
      upiId: settings.upiId,
      logoUrl: clean(row?['logo_url']),
    ),
    gstType: settings.gstType,
  );
});

/// Prints KOTs and bills for a restaurant using its saved printing setup.
final printCoordinatorProvider = Provider.family<PrintCoordinator, String>((
  ref,
  companyId,
) {
  return PrintCoordinator(
    service: ref.read(printServiceProvider),
    loadPrinters: () => ref.read(printersProvider(companyId).future),
    loadSetup: () => ref.read(printSetupProvider(companyId).future),
  );
});
