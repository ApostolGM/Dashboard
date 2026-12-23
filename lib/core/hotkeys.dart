import 'package:flutter/services.dart';

const Map<String, String> defaultHotkeys = {
  'search': 'Ctrl+F',
  'add_node': 'A',
  'link': 'L',
  'sync': 'Ctrl+S',
  'fit': 'F',
  'edit': 'F2',
  'duplicate': 'Ctrl+D',
  'delete': 'Delete',
  'group_into': 'G',
  'ungroup': 'Shift+G',
  'toggle_collapse': 'Space',
  'status_todo': 'Alt+1',
  'status_doing': 'Alt+2',
  'status_done': 'Alt+3',
  'escape': 'Escape',
  'layout_grid': 'Ctrl+1',
  'layout_tree': 'Ctrl+2',
  'layout_reset': 'Ctrl+0',
  'toggle_view': 'Ctrl+T',
  'remove_links': 'Ctrl+Shift+L',
};

String comboFromEvent(KeyEvent event) {
  final hk = HardwareKeyboard.instance;
  final ctrl = hk.isControlPressed;
  final shift = hk.isShiftPressed;
  final alt = hk.isAltPressed;
  final meta = hk.isMetaPressed;

  final key = event.logicalKey;
  if (key == LogicalKeyboardKey.controlLeft ||
      key == LogicalKeyboardKey.controlRight ||
      key == LogicalKeyboardKey.shiftLeft ||
      key == LogicalKeyboardKey.shiftRight ||
      key == LogicalKeyboardKey.altLeft ||
      key == LogicalKeyboardKey.altRight ||
      key == LogicalKeyboardKey.metaLeft ||
      key == LogicalKeyboardKey.metaRight) {
    return '';
  }

  final parts = <String>[];
  if (ctrl) parts.add('Ctrl');
  if (alt) parts.add('Alt');
  if (shift) parts.add('Shift');
  if (meta) parts.add('Meta');
  parts.add(key.keyLabel.toUpperCase());
  return parts.join('+');
}

bool matchesCombo(KeyEvent event, String combo) {
  final normalized = combo.trim();
  if (normalized.isEmpty) return false;

  final parts = normalized
      .split('+')
      .map((e) => e.trim().toUpperCase())
      .where((e) => e.isNotEmpty)
      .toList();
  if (parts.isEmpty) return false;

  final keyPart = parts.lastWhere(
    (p) => p != 'CTRL' && p != 'SHIFT' && p != 'ALT' && p != 'META',
    orElse: () => '',
  );
  if (keyPart.isEmpty) return false;

  final hk = HardwareKeyboard.instance;
  if (hk.isControlPressed != parts.contains('CTRL')) return false;
  if (hk.isShiftPressed != parts.contains('SHIFT')) return false;
  if (hk.isAltPressed != parts.contains('ALT')) return false;
  if (hk.isMetaPressed != parts.contains('META')) return false;

  final rawLabel = event.logicalKey.keyLabel.toUpperCase();
  final normLabel = rawLabel.trim().isEmpty && event.logicalKey == LogicalKeyboardKey.space ? 'SPACE' : rawLabel;
  return normLabel == keyPart;
}