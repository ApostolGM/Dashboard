import 'package:flutter/material.dart';
import '../../core/board_state.dart';
import '../../core/models.dart';

class TimelineView extends StatelessWidget {
  final BoardState state;
  const TimelineView({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final startOfToday = DateTime(today.year, today.month, today.day);
    final withDates = state.activeNodes
        .where((n) => n.dueDate != null)
        .map((n) => n.dueDate!)
        .toList();
    final all = [...withDates, startOfToday];
    var minD = all.reduce((a, b) => a.isBefore(b) ? a : b);
    var maxD = all.reduce((a, b) => a.isAfter(b) ? a : b);
    minD = minD.subtract(const Duration(days: 2));
    maxD = maxD.add(const Duration(days: 2));

    final days = <DateTime>[];
    var cur = DateTime(minD.year, minD.month, minD.day);
    final end = DateTime(maxD.year, maxD.month, maxD.day);
    while (!cur.isAfter(end)) {
      days.add(cur);
      cur = cur.add(const Duration(days: 1));
    }

    final noDate = state.activeNodes.where((n) => n.dueDate == null).toList();

    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            itemCount: days.length,
            itemBuilder: (_, i) {
              final day = days[i];
              final isToday = day.year == startOfToday.year &&
                  day.month == startOfToday.month &&
                  day.day == startOfToday.day;
              final isPast = day.isBefore(startOfToday);
              final dayNodes = state.activeNodes
                  .where((n) => n.dueDate != null && _sameDay(n.dueDate!, day))
                  .toList();

              return DragTarget<String>(
                onWillAcceptWithDetails: (_) => true,
                onAcceptWithDetails: (d) => state.setDueDate(d.data, day),
                builder: (context, candidate, rejected) {
                  final isTarget = candidate.isNotEmpty;
                  return Container(
                    width: 130,
                    margin: const EdgeInsets.only(right: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: isTarget
                          ? Colors.white.withValues(alpha: 0.06)
                          : (isToday
                              ? Colors.white.withValues(alpha: 0.025)
                              : Colors.transparent),
                      borderRadius: BorderRadius.circular(10),
                      border: Border(
                        right: BorderSide(
                          color: isToday ? const Color(0xFF3A3F4B) : const Color(0xFF2A2E37),
                          width: 1,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            children: [
                              Text(
                                _dow(day.weekday),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isToday ? Colors.white : const Color(0xFF8B93A1),
                                  fontWeight: isToday ? FontWeight.w600 : FontWeight.normal,
                                ),
                              ),
                              Text(
                                '${day.day}',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: isToday
                                      ? Colors.white
                                      : (isPast ? const Color(0xFF6B7280) : const Color(0xFFE6E8EC)),
                                ),
                              ),
                              if (isToday)
                                Container(
                                  margin: const EdgeInsets.only(top: 2),
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text('сегодня', style: TextStyle(fontSize: 9, color: Colors.white)),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ListView(
                            children: dayNodes
                                .map((n) => _TimelineCard(
                                      state: state,
                                      node: n,
                                      isOverdue: isPast && n.status != 'done',
                                    ))
                                .toList(),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
        if (noDate.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: Color(0xFF121318),
              border: Border(top: BorderSide(color: Color(0xFF2D3139))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Без срока', style: TextStyle(fontSize: 12, color: Color(0xFF8B93A1), fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8, runSpacing: 8,
                  children: noDate
                      .map((n) => SizedBox(
                            width: 220,
                            child: _TimelineCard(state: state, node: n, isOverdue: false),
                          ))
                      .toList(),
                ),
              ],
            ),
          ),
      ],
    );
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _dow(int weekday) {
    const names = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    return names[weekday - 1];
  }
}

class _TimelineCard extends StatelessWidget {
  final BoardState state;
  final BoardNode node;
  final bool isOverdue;
  const _TimelineCard({required this.state, required this.node, required this.isOverdue});

  @override
  Widget build(BuildContext context) {
    final def = state.theme.getType(node.type) ?? state.theme.fallbackType;
    final accent = node.color != null ? Color(node.color!) : def.color;
    Color? statusColor;
    if (node.status == 'doing') statusColor = const Color(0xFFD4A44C);
    if (node.status == 'done') statusColor = const Color(0xFF6CB26C);

    final card = Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: isOverdue
              ? const [Color(0xFF2C2224), Color(0xFF221A1C)]
              : const [Color(0xFF252830), Color(0xFF1E2127)],
        ),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: isOverdue ? const Color(0xFF5A2A2A) : const Color(0xFF343844)),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 22, height: 22,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: accent.withValues(alpha: 0.32)),
                ),
                child: Icon(def.icon, size: 12, color: accent),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  node.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: node.status == 'done' ? const Color(0xFF8B93A1) : const Color(0xFFEAECEF),
                    decoration: node.status == 'done' ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (statusColor != null)
                Container(
                  width: 8, height: 8,
                  decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                ),
            ],
          ),
          if (isOverdue)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Просрочено', style: TextStyle(fontSize: 10, color: Color(0xFFEF8A8A), fontWeight: FontWeight.w600)),
            ),
        ],
      ),
    );

    return LongPressDraggable<String>(
      data: node.id,
      feedback: Material(
        color: Colors.transparent,
        child: SizedBox(width: 200, child: Opacity(opacity: 0.95, child: card)),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: card),
      child: GestureDetector(
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: node.dueDate ?? DateTime.now(),
            firstDate: DateTime(2020),
            lastDate: DateTime(2100),
          );
          if (picked != null) state.setDueDate(node.id, picked);
        },
        child: card,
      ),
    );
  }
}