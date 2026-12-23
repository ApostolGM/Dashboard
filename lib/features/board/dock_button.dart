import 'package:flutter/material.dart';

class DockButton extends StatefulWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final bool active;
  final Color? color;

  const DockButton({
    super.key, required this.icon, required this.tip, required this.onTap,
    this.active = false, this.color,
  });

  @override
  State<DockButton> createState() => _DockButtonState();
}

class _DockButtonState extends State<DockButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isActive = widget.active || _pressed;
    final fg = widget.color ??
        (isActive ? Colors.white : (_hover ? Colors.white : const Color(0xFFB0B7C3)));

    return Tooltip(
      message: widget.tip,
      waitDuration: const Duration(milliseconds: 350),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() { _hover = false; _pressed = false; }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            width: 40, height: 40,
            decoration: BoxDecoration(
              color: isActive
                  ? Colors.white.withValues(alpha: 0.12)
                  : (_hover ? Colors.white.withValues(alpha: 0.08) : Colors.transparent),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: isActive ? Colors.white.withValues(alpha: 0.28) : Colors.transparent,
                width: 1,
              ),
            ),
            child: Icon(widget.icon, size: 20, color: fg),
          ),
        ),
      ),
    );
  }
}