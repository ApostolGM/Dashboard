import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/board_state.dart';
import '../../core/models.dart';

Future<void> editNodeDialog(BuildContext context, BoardState state, BoardNode n) async {
  final res = await showDialog<String>(
    context: context,
    builder: (ctx) => _EditNodeDialog(initialText: n.text),
  );
  if (res != null && res.trim().isNotEmpty) {
    state.editNodeText(n.id, res.trim());
  }
}

class _EditNodeDialog extends StatefulWidget {
  final String initialText;
  const _EditNodeDialog({required this.initialText});
  @override
  State<_EditNodeDialog> createState() => _EditNodeDialogState();
}

class _EditNodeDialogState extends State<_EditNodeDialog> {
  late final TextEditingController _ctrl;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialText);
    _focusNode.onKeyEvent = (node, event) {
      if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.enter) {
        if (HardwareKeyboard.instance.isShiftPressed) {
          return KeyEventResult.ignored;
        }
        Navigator.pop(context, _ctrl.text);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Текст'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 300),
        child: TextField(
          controller: _ctrl,
          focusNode: _focusNode,
          autofocus: true,
          maxLines: null,
          decoration: const InputDecoration(hintText: 'Введите текст...'),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        TextButton(onPressed: () => Navigator.pop(context, _ctrl.text), child: const Text('OK')),
      ],
    );
  }
}

Future<void> showGroupPicker(BuildContext context, BoardState state, BoardNode n) async {
  final all = state.visibleNodes.where((o) => o.id != n.id).toList();
  final candidates = <BoardNode>[];
  for (final o in all) {
    bool isDescendant = false;
    String? cursor = o.groupId;
    final visited = <String>{};
    while (cursor != null) {
      if (cursor == n.id) { isDescendant = true; break; }
      if (!visited.add(cursor)) break;
      cursor = state.getNode(cursor)?.groupId;
    }
    if (!isDescendant) candidates.add(o);
  }
  if (candidates.isEmpty) return;
  final searchCtrl = TextEditingController();
  final selected = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        final query = searchCtrl.text.toLowerCase();
        final filtered = query.isEmpty
            ? candidates
            : candidates.where((c) => c.text.toLowerCase().contains(query)).toList();
        return AlertDialog(
          title: const Text('В группу к...'),
          content: SizedBox(
            width: 320, height: 420,
            child: Column(
              children: [
                TextField(
                  controller: searchCtrl, autofocus: true,
                  decoration: const InputDecoration(hintText: 'Поиск...', prefixIcon: Icon(Icons.search_rounded)),
                  onChanged: (_) => setDlg(() {}),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(child: Text('Ничего не найдено'))
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (_, i) => ListTile(
                            title: Text(filtered[i].text, overflow: TextOverflow.ellipsis),
                            onTap: () => Navigator.pop(ctx, filtered[i].id),
                          ),
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          ],
        );
      },
    ),
  );
  if (selected != null) state.setGroup(n.id, selected);
}

Future<void> confirmDeleteNode(BuildContext context, BoardState state, BoardNode n) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Удалить?'),
      content: Text(n.text),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Нет')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Да')),
      ],
    ),
  );
  if (ok == true) state.deleteNode(n.id);
}