import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/board_state.dart';
import '../../core/hotkeys.dart';

Future<void> showHotkeysDialog(BuildContext context, BoardState state) async {
  const actions = [
    ('search', 'Поиск'),
    ('add_node', 'Добавить узел'),
    ('link', 'Режим связывания'),
    ('sync', 'Синхронизация'),
    ('fit', 'Показать всё'),
    ('edit', 'Редактировать выбранный'),
    ('duplicate', 'Дублировать выбранный'),
    ('delete', 'Удалить выбранный'),
    ('group_into', 'В группу...'),
    ('ungroup', 'Убрать из группы'),
    ('toggle_collapse', 'Свернуть/развернуть'),
    ('status_todo', 'Статус: Запланировано'),
    ('status_doing', 'Статус: В работе'),
    ('status_done', 'Статус: Готово'),
    ('escape', 'Снять выделение / Esc'),
    ('layout_grid', 'Автосортировка: Сетка'),
    ('layout_tree', 'Автосортировка: Дерево'),
    ('layout_reset', 'Автосортировка: Сброс'),
    ('toggle_view', 'Переключить вид (доска/таймлайн)'),
    ('remove_links', 'Убрать все связи у выбранного'),
  ];

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) => AlertDialog(
        title: const Text('Горячие клавиши'),
        content: SizedBox(
          width: 420, height: 520,
          child: ListView(
            children: actions.map((a) {
              final id = a.$1, title = a.$2;
              final combo = state.hotkeys[id] ?? '';
              return ListTile(
                dense: true,
                title: Text(title),
                trailing: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () async {
                    final newCombo = await showDialog<String>(
                      context: ctx,
                      builder: (_) => _HotkeyCaptureDialog(actionTitle: title),
                    );
                    if (newCombo != null) { state.setHotkey(id, newCombo); setDlg(() {}); }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2A2E37),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF3A3F4A)),
                    ),
                    child: Text(combo.isEmpty ? '—' : combo, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        actions: [
          TextButton(onPressed: () { state.resetHotkeys(); setDlg(() {}); }, child: const Text('Сбросить')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Готово')),
        ],
      ),
    ),
  );
}

class _HotkeyCaptureDialog extends StatelessWidget {
  final String actionTitle;
  const _HotkeyCaptureDialog({required this.actionTitle});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Назначить: $actionTitle'),
      content: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent) {
            final combo = comboFromEvent(event);
            if (combo.isNotEmpty) {
              if (combo == 'ESCAPE') { Navigator.pop(context); return KeyEventResult.handled; }
              Navigator.pop(context, combo);
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Нажмите новое сочетание клавиш...'),
            SizedBox(height: 12),
            Text('Esc — отмена', style: TextStyle(color: Color(0xFF8B93A1), fontSize: 12)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
      ],
    );
  }
}