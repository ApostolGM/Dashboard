import 'package:flutter/material.dart';
import '../../core/board_state.dart';

class SearchDialog extends StatefulWidget {
  final BoardState state;
  const SearchDialog({super.key, required this.state});

  @override
  State<SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<SearchDialog> {
  final ctrl = TextEditingController();
  String query = '';
  String? typeFilter;
  String? statusFilter;

  @override
  void dispose() { ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final all = widget.state.activeNodes;
    final q = query.toLowerCase();
    var filtered = all.where((n) {
      if (q.isNotEmpty && !n.text.toLowerCase().contains(q)) return false;
      if (typeFilter != null && n.type != typeFilter) return false;
      if (statusFilter != null && n.status != statusFilter) return false;
      return true;
    }).toList();

    final types = widget.state.theme.types;
    final statuses = [
      ('todo', 'Запланировано'),
      ('doing', 'В работе'),
      ('done', 'Готово'),
    ];

    return AlertDialog(
      title: const Text('Поиск'),
      content: SizedBox(
        width: 420, height: 480,
        child: Column(
          children: [
            TextField(
              controller: ctrl, autofocus: true,
              decoration: const InputDecoration(hintText: 'Что ищем?', prefixIcon: Icon(Icons.search_rounded)),
              onChanged: (v) => setState(() => query = v),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6, runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Все типы'),
                  selected: typeFilter == null,
                  onSelected: (_) => setState(() => typeFilter = null),
                ),
                ...types.map((t) => ChoiceChip(
                  label: Text(t.label),
                  selected: typeFilter == t.key,
                  onSelected: (_) => setState(() => typeFilter = t.key),
                )),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6, runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Все статусы'),
                  selected: statusFilter == null,
                  onSelected: (_) => setState(() => statusFilter = null),
                ),
                ...statuses.map((s) => ChoiceChip(
                  label: Text(s.$2),
                  selected: statusFilter == s.$1,
                  onSelected: (_) => setState(() => statusFilter = s.$1),
                )),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: filtered.isEmpty
                  ? Center(child: Text(q.isEmpty ? 'Нет узлов' : 'Ничего не найдено'))
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final n = filtered[i];
                        return ListTile(
                          title: Text(n.text, overflow: TextOverflow.ellipsis),
                          subtitle: n.groupId != null ? const Text('в группе', style: TextStyle(color: Color(0xFF8B93A1), fontSize: 12)) : null,
                          onTap: () => Navigator.pop(context, n),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Закрыть')),
      ],
    );
  }
}