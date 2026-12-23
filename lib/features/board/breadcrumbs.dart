import 'package:flutter/material.dart';
import '../../core/board_state.dart';
import '../../core/models.dart';

class Breadcrumbs extends StatelessWidget {
  final BoardState state;
  final void Function(BoardNode) onCenterNode;
  const Breadcrumbs({super.key, required this.state, required this.onCenterNode});

  @override
  Widget build(BuildContext context) {
    final id = state.selectedNodeId;
    if (id == null) return const SizedBox.shrink();
    final node = state.getNode(id);
    if (node == null) return const SizedBox.shrink();

    final chain = <BoardNode>[node];
    String? cursor = node.groupId;
    final visited = <String>{};
    while (cursor != null) {
      if (!visited.add(cursor)) break;
      final p = state.getNode(cursor);
      if (p == null) break;
      chain.insert(0, p);
      cursor = p.groupId;
    }

    final boardName = state.activeBoard?.name ?? 'Доска';
    final children = <Widget>[];
    children.add(_crumb(boardName, null, context));
    for (final n in chain) {
      children.add(const Padding(
        padding: EdgeInsets.symmetric(horizontal: 2),
        child: Icon(Icons.chevron_right_rounded, size: 16, color: Color(0xFF4B5563)),
      ));
      children.add(_crumb(n.text, n, context));
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xF217191E),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF2D3139)),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }

  Widget _crumb(String label, BoardNode? node, BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () {
        if (node == null) {
          state.clearSelection();
        } else {
          state.selectNode(node.id);
          onCenterNode(node);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 150),
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: node == null ? const Color(0xFF8B93A1) : const Color(0xFFF1F3F5),
              fontSize: 12,
              fontWeight: node == null ? FontWeight.w500 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}