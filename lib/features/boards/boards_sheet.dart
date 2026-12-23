import 'package:flutter/material.dart';
import '../../core/board_state.dart';

Future<void> showBoardsSheet(BuildContext context, BoardState state, VoidCallback onFit) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF1E2127),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) {
        final list = state.visibleBoards;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    children: [
                      const Expanded(child: Text('Доски', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
                      TextButton.icon(
                        onPressed: () async {
                          final name = await _askBoardName(ctx);
                          if (name == null) return;
                          state.createBoard(name);
                          if (ctx.mounted) Navigator.pop(ctx);
                          onFit();
                        },
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Новая'),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: list.map((b) {
                      final isActive = b.id == state.activeBoardId;
                      final count = b.nodes.where((n) => !n.deleted).length;
                      return ListTile(
                        leading: Icon(
                          isActive ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                          color: isActive ? const Color(0xFFE5E7EB) : const Color(0xFF6B7280),
                        ),
                        title: Text(b.name, overflow: TextOverflow.ellipsis),
                        subtitle: Text('$count узлов', style: const TextStyle(color: Color(0xFF8B93A1), fontSize: 12)),
                        trailing: PopupMenuButton<String>(
                          icon: const Icon(Icons.more_horiz_rounded, color: Color(0xFF8B93A1)),
                          onSelected: (v) async {
                            if (v == 'rename') {
                              final name = await _askBoardName(ctx, initial: b.name);
                              if (name != null) { state.renameBoard(b.id, name); setSheet(() {}); }
                            } else if (v == 'delete') {
                              final ok = await showDialog<bool>(
                                context: ctx,
                                builder: (c) => AlertDialog(
                                  title: Text('Удалить «${b.name}»?'),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Нет')),
                                    TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Да')),
                                  ],
                                ),
                              );
                              if (ok == true) { state.deleteBoard(b.id); setSheet(() {}); onFit(); }
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'rename', child: Text('Переименовать')),
                            PopupMenuItem(value: 'delete', child: Text('Удалить')),
                          ],
                        ),
                        onTap: () { state.switchBoard(b.id); Navigator.pop(ctx); onFit(); },
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<String?> _askBoardName(BuildContext context, {String? initial}) async {
  final ctrl = TextEditingController(text: initial ?? '');
  final res = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(initial == null ? 'Новая доска' : 'Переименовать'),
      content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(hintText: 'Название')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
        TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('OK')),
      ],
    ),
  );
  if (res == null || res.isEmpty) return null;
  return res;
}