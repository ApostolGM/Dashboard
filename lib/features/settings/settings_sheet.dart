import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/board_state.dart';
import '../../core/themes.dart';
import '../hotkeys/hotkeys_dialog.dart';

Future<void> showSettingsSheet(BuildContext context, BoardState state, VoidCallback onFit) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF1E2127),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Тема', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: state.theme.id,
              onChanged: (v) {
                if (v == null) return;
                final t = allThemes.firstWhere((t) => t.id == v);
                state.setTheme(t);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Column(
                children: allThemes.map((t) => RadioListTile<String>(
                  value: t.id,
                  title: Text(t.name),
                )).toList(),
              ),
            ),
            const Divider(height: 32),
            ListTile(
              leading: const Icon(Icons.keyboard_outlined),
              title: const Text('Горячие клавиши'),
              subtitle: const Text('Настроить бинды действий', style: TextStyle(color: Color(0xFF8B93A1), fontSize: 12)),
              onTap: () {
                Navigator.pop(ctx);
                showHotkeysDialog(context, state);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Экспорт доски в JSON (в буфер)'),
              onTap: () async {
                final data = {
                  'nodes': state.nodes.map((n) => n.toJson()).toList(),
                  'edges': state.edges.map((e) => e.toJson()).toList(),
                };
                await Clipboard.setData(ClipboardData(text: jsonEncode(data)));
                if (ctx.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Скопировано')));
                  Navigator.pop(ctx);
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.paste_rounded),
              title: const Text('Импорт JSON в текущую доску'),
              onTap: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                if (data?.text == null) return;
                try {
                  final parsed = jsonDecode(data!.text!) as Map<String, dynamic>;
                  state.applyJson(parsed);
                  await state.save();
                  onFit();
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Импортировано')));
                    Navigator.pop(ctx);
                  }
                } catch (e) {
                  if (ctx.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e')));
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever_rounded, color: Color(0xFFEF8A8A)),
              title: const Text('Очистить текущую доску'),
              onTap: () async {
                final ok = await showDialog<bool>(
                  context: ctx,
                  builder: (c) => AlertDialog(
                    title: const Text('Удалить всё на этой доске?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Нет')),
                      TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Да')),
                    ],
                  ),
                );
                if (ok == true) {
                  state.clearCurrentBoard();
                  if (ctx.mounted) Navigator.pop(ctx);
                }
              },
            ),
          ],
        ),
      ),
    ),
  );
}