import 'package:flutter/widgets.dart';

/// Dispatched by workspace screens (such as the POS terminal) when opening a
/// right-side drawer so the app shell can collapse or close an open left nav.
class CollapseLeftNavNotification extends Notification {
  const CollapseLeftNavNotification();
}
