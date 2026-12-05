import 'package:flutter/material.dart';
import 'window_class.dart';

/// Leading button for screens that have their own [Scaffold]/[AppBar] but are
/// shown *inside* the signed-in shell (home_shell.dart) rather than pushed.
///
/// - Pushed on a route (can pop) → back arrow, same as the default AppBar.
/// - Embedded in the shell on a narrow window → menu icon that opens the
///   shell's drawer. The screen's own Scaffold has no drawer, so the default
///   AppBar would show nothing here; this walks up to the first ancestor
///   Scaffold that has one.
/// - Embedded on a wide window (permanent side nav) → nothing.
class ShellMenuButton extends StatelessWidget {
  const ShellMenuButton({super.key, this.color});

  final Color? color;

  static ScaffoldState? _drawerScaffold(BuildContext context) {
    var scaffold = Scaffold.maybeOf(context);
    while (scaffold != null && !scaffold.hasDrawer) {
      scaffold = Scaffold.maybeOf(scaffold.context);
    }
    return scaffold;
  }

  @override
  Widget build(BuildContext context) {
    if (Navigator.of(context).canPop()) {
      return IconButton(
        icon: Icon(Icons.arrow_back_ios_new_rounded, color: color),
        onPressed: () => Navigator.of(context).pop(),
      );
    }
    final drawerScaffold = _drawerScaffold(context);
    if (context.isWideWindow || drawerScaffold == null) {
      return const SizedBox.shrink();
    }
    return IconButton(
      icon: Icon(Icons.menu_rounded, color: color),
      onPressed: drawerScaffold.openDrawer,
    );
  }
}
