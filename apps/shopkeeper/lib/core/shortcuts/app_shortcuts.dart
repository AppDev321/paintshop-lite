import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

enum AppShortcut {
  search('Ctrl+K', LogicalKeyboardKey.keyK, control: true),
  newBill('F2', LogicalKeyboardKey.f2),
  heldBills('F3', LogicalKeyboardKey.f3),
  oldBills('F4', LogicalKeyboardKey.f4),
  returns('F5', LogicalKeyboardKey.f5),
  additionalGoods('F6', LogicalKeyboardKey.f6),
  customerCollection('F7', LogicalKeyboardKey.f7),
  painterPayment('F8', LogicalKeyboardKey.f8),
  save('Ctrl+S', LogicalKeyboardKey.keyS, control: true),
  print('Ctrl+P', LogicalKeyboardKey.keyP, control: true),
  dismiss('Esc', LogicalKeyboardKey.escape);

  const AppShortcut(this.label, this.key, {this.control = false});

  final String label;
  final LogicalKeyboardKey key;
  final bool control;

  bool matches(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    return event.logicalKey == key &&
        keyboard.isControlPressed == control &&
        !keyboard.isAltPressed &&
        !keyboard.isShiftPressed &&
        !keyboard.isMetaPressed;
  }
}

class AppShortcutScope extends StatelessWidget {
  const AppShortcutScope({
    super.key,
    required this.child,
    required this.actions,
    this.enabled = true,
  });

  final Widget child;
  final Map<AppShortcut, VoidCallback> actions;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (!enabled || event is! KeyDownEvent) {
          return KeyEventResult.ignored;
        }
        if (ModalRoute.of(context)?.isCurrent == false) {
          return KeyEventResult.ignored;
        }
        final focusContext = FocusManager.instance.primaryFocus?.context;
        final editing =
            focusContext?.findAncestorWidgetOfExactType<EditableText>() != null;
        for (final entry in actions.entries) {
          if (!entry.key.matches(event)) continue;
          if (editing &&
              entry.key != AppShortcut.save &&
              entry.key != AppShortcut.dismiss) {
            return KeyEventResult.ignored;
          }
          entry.value();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    );
  }
}
