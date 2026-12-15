import 'dart:math' as math;

import 'package:cafe/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A dish, or one variant of it, as a tile of the order menu.
typedef MenuEntry = (Item, ItemVariant?);

String menuEntryKey(Item item, ItemVariant? variant) =>
    '${item.id}_${variant?.id ?? ''}';

/// The dish Enter will add while searching, and the arrow keys that choose it.
class MenuHighlight {
  MenuHighlight(this._search);

  final TextEditingController _search;

  /// Scrolls the menu grid.
  final scroll = ScrollController();

  /// Dishes closed for the session; the highlight does not start on them.
  bool Function(Item item, [ItemVariant? variant]) isClosed = (_, [__]) => false;

  /// Chosen dish; null means the first open match. Kept by key, so a menu refresh
  /// does not move it to another dish.
  String? _key;

  // Shape of the grid on screen, see [setGrid].
  int _columns = 1;
  double _tileHeight = 0;
  double _spacing = 0;
  double _topPadding = 0;

  void dispose() => scroll.dispose();

  /// The grid reports its shape each time it is laid out.
  void setGrid({
    required int columns,
    required double tileHeight,
    required double spacing,
    required double topPadding,
  }) {
    _columns = columns;
    _tileHeight = tileHeight;
    _spacing = spacing;
    _topPadding = topPadding;
  }

  /// Position of the highlighted dish, or -1 when nothing is searched.
  int indexIn(List<MenuEntry> visible) {
    if (_search.text.trim().isEmpty || visible.isEmpty) return -1;
    final chosen = _key == null
        ? -1
        : visible.indexWhere((e) => menuEntryKey(e.$1, e.$2) == _key);
    if (chosen >= 0) return chosen;
    // All closed: the first one.
    return math.max(0, visible.indexWhere((e) => !isClosed(e.$1, e.$2)));
  }

  /// Back to the first open match, for a new search text.
  void reset() {
    _key = null;
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  /// Moves the highlight for an arrow key. False leaves the key to the text
  /// box.
  bool handleKey(KeyEvent event, List<MenuEntry> visible) {
    if (event is KeyUpEvent) return false;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed ||
        keys.isMetaPressed ||
        keys.isAltPressed ||
        keys.isShiftPressed) {
      return false;
    }
    final index = indexIn(visible);
    if (index < 0) return false;

    final last = visible.length - 1;
    // Left/right belong to the text cursor while it is inside the word.
    final atEnd = _search.selection.end == _search.text.length;
    final int next;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight when atEnd:
        next = math.min(index + 1, last);
      case LogicalKeyboardKey.arrowLeft when atEnd && index > 0:
        next = index - 1;
      case LogicalKeyboardKey.arrowDown:
        final hasRowBelow = index ~/ _columns < last ~/ _columns;
        next = hasRowBelow ? math.min(index + _columns, last) : index;
      case LogicalKeyboardKey.arrowUp:
        next = index >= _columns ? index - _columns : index;
      default:
        return false;
    }
    final (item, variant) = visible[next];
    _key = menuEntryKey(item, variant);
    _scrollTo(next);
    return true;
  }

  void _scrollTo(int index) {
    if (!scroll.hasClients) return;
    final position = scroll.position;
    final rowTop = index ~/ _columns * (_tileHeight + _spacing);
    final rowBottom = rowTop + _tileHeight + 2 * _topPadding;
    final target = math
        .min(
          math.max(position.pixels, rowBottom - position.viewportDimension),
          rowTop,
        )
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if (target != position.pixels) scroll.jumpTo(target);
  }
}
