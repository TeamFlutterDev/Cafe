import 'package:flutter/widgets.dart';

/// Dispatched by workspace screens (such as the POS terminal) when opening a
/// right-side drawer so the app shell can collapse or close an open left nav.
class CollapseLeftNavNotification extends Notification {
  const CollapseLeftNavNotification();
}

/// Dispatched by workspace headers (e.g. POS or Tables top bar) when the user
/// taps the Local sync status pill so the shell navigates in-place to the
/// `Sync & Offline` screen while keeping the navigation rail visible.
class OpenSyncNotification extends Notification {
  const OpenSyncNotification();
}

/// Dispatched by [SchemaWarningBanner] when the user taps "Update now" in
/// Local mode so the shell opens Settings → Tax & other settings and launches
/// the in-place schema update dialog.
class OpenLocalSchemaUpdateNotification extends Notification {
  const OpenLocalSchemaUpdateNotification();
}

/// Dispatched by [ItemVariantScreen] when the user selects "Edit recipe" so
/// the shell navigates in-place to Stock & Inventory → Recipes & COGS with
/// [variantId] selected.
class OpenStockRecipeNotification extends Notification {
  OpenStockRecipeNotification(this.variantId);

  final String variantId;
  bool handled = false;
}
