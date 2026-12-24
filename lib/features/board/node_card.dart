import 'package:flutter/material.dart';
import '../../core/board_state.dart';
import '../../core/models.dart';
import 'dart:io';

class NodeCard extends StatefulWidget {
  final BoardNode node;
  final NodeTypeDef def;
  final bool selected;
  final BoardState state;
  final bool isDropTarget;
  final int childCount;

  const NodeCard({
    super.key,
    required this.node,
    required this.def,
    required this.selected,
    required this.state,
    required this.childCount,
    this.isDropTarget = false,
  });

  @override
  State<NodeCard> createState() => _NodeCardState();
}

class _NodeCardState extends State<NodeCard> {
  bool _hover = false;
  late String _sizeFingerprint;

  String _currentSizeFingerprint() {
    final node = widget.node;
    return [
      node.id,
      node.text,
      node.type,
      widget.state.previewPaths[node.id] ?? '',
      widget.childCount.toString(),
    ].join('|');
  }

  void _reportSize() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      if (box != null) {
        final newSize = box.size;
        final cur = widget.state.nodeSizes[widget.node.id];
        if (cur == null ||
            (cur.width - newSize.width).abs() > 0.5 ||
            (cur.height - newSize.height).abs() > 0.5) {
          widget.state.nodeSizes[widget.node.id] = newSize;
          widget.state.refresh();
        }
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _sizeFingerprint = _currentSizeFingerprint();
    _reportSize();
  }

  @override
  void didUpdateWidget(covariant NodeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextFingerprint = _currentSizeFingerprint();
    if (nextFingerprint != _sizeFingerprint) {
      _sizeFingerprint = nextFingerprint;
      _reportSize();
    }
  }

  @override
  Widget build(BuildContext context) {
    final def = widget.def;
    final accent = widget.node.color != null ? Color(widget.node.color!) : def.color;
    final previewPath = widget.state.previewPaths[widget.node.id];

    Color borderColor;
    double borderWidth;
    List<BoxShadow> shadows;

    if (widget.isDropTarget) {
      borderColor = Colors.white; borderWidth = 2.5;
      shadows = [
        BoxShadow(color: Colors.white.withValues(alpha: 0.32), blurRadius: 18, spreadRadius: 1),
        const BoxShadow(color: Colors.black45, blurRadius: 12, offset: Offset(0, 4)),
      ];
    } else if (widget.selected) {
      borderColor = const Color(0xFFE5E7EB); borderWidth = 2.0;
      shadows = [
        BoxShadow(color: Colors.white.withValues(alpha: 0.10), blurRadius: 14),
        const BoxShadow(color: Colors.black45, blurRadius: 12, offset: Offset(0, 4)),
      ];
    } else if (_hover) {
      borderColor = const Color(0xFF5B6272); borderWidth = 1.5;
      shadows = const [BoxShadow(color: Colors.black45, blurRadius: 12, offset: Offset(0, 4))];
    } else {
      borderColor = const Color(0xFF343844); borderWidth = 1.0;
      shadows = const [BoxShadow(color: Colors.black38, blurRadius: 10, offset: Offset(0, 3))];
    }

    final bgColors = _hover || widget.selected || widget.isDropTarget
        ? const [Color(0xFF2A2E37), Color(0xFF22252C)]
        : const [Color(0xFF252830), Color(0xFF1E2127)];

    Color? statusColor;
    if (widget.node.status == 'doing') statusColor = const Color(0xFFD4A44C);
    if (widget.node.status == 'done') statusColor = const Color(0xFF6CB26C);

    final hasChildren = widget.childCount > 0;
    final tooltipText = hasChildren
        ? widget.state.childrenOf(widget.node.id).take(5).map((c) => c.text).join(', ') +
            (widget.childCount > 5 ? '...' : '')
        : '';

    return MouseRegion(
      cursor: widget.state.linkMode ? SystemMouseCursors.click : SystemMouseCursors.grab,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        constraints: const BoxConstraints(maxWidth: 250),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight, colors: bgColors,
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: borderWidth),
          boxShadow: shadows,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasChildren)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.state.linkMode ? null : () => widget.state.toggleCollapse(widget.node.id),
                    child: Container(
                      width: 22, height: 22,
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      alignment: Alignment.center,
                      child: AnimatedRotation(
                        turns: widget.node.collapsed ? -0.25 : 0,
                        duration: const Duration(milliseconds: 150),
                        curve: Curves.easeOut,
                        child: const Icon(Icons.expand_more_rounded, size: 18, color: Color(0xFF9CA3AF)),
                      ),
                    ),
                  ),
                SizedBox(
                  width: 32, height: 32,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: accent.withValues(alpha: 0.32), width: 1),
                        ),
                        child: Icon(def.icon, size: 17, color: accent),
                      ),
                      if (statusColor != null)
                        Positioned(
                          right: -3, top: -3,
                          child: Container(
                            width: 10, height: 10,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                              border: Border.all(color: const Color(0xFF20232A), width: 2),
                              boxShadow: [BoxShadow(color: statusColor.withValues(alpha: 0.45), blurRadius: 4)],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    widget.node.text,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFEAECEF), fontWeight: FontWeight.w500, fontSize: 14, height: 1.25,
                    ),
                  ),
                ),
                if (hasChildren)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Tooltip(
                      message: tooltipText,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${widget.childCount}',
                          style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 11, fontWeight: FontWeight.w600, height: 1.1),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (previewPath != null) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: 226,
                child: AspectRatio(
                  aspectRatio: 16 / 10,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(previewPath),
                      key: ValueKey(previewPath),
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}