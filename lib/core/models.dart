import 'package:flutter/material.dart';

class NodeTypeDef {
  final String key;
  final String label;
  final Color color;
  final IconData icon;
  final bool isCircle;
  final bool isRoot;

  const NodeTypeDef({
    required this.key,
    required this.label,
    required this.color,
    required this.icon,
    this.isCircle = false,
    this.isRoot = false,
  });
}

class BoardTheme {
  final String id;
  final String name;
  final List<NodeTypeDef> types;

  const BoardTheme({
    required this.id,
    required this.name,
    required this.types,
  });

  NodeTypeDef? getType(String key) {
    for (final t in types) {
      if (t.key == key) return t;
    }
    return null;
  }

  NodeTypeDef get fallbackType => types.last;
}

enum BoardViewMode { board, timeline }

class BoardNode {
  final String id;
  double x, y;
  String text;
  String type;
  int updatedAt;
  bool deleted;
  int? color;
  String? groupId;
  bool collapsed;
  String status;
  DateTime? dueDate;
  String? scriptCode;
  String? scriptLanguage;

  BoardNode({
    required this.id,
    required this.x,
    required this.y,
    required this.text,
    required this.type,
    required this.updatedAt,
    this.deleted = false,
    this.color,
    this.groupId,
    this.collapsed = false,
    this.status = 'todo',
    this.dueDate,
    this.scriptCode,
    this.scriptLanguage,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        'text': text,
        'type': type,
        'updatedAt': updatedAt,
        'deleted': deleted,
        if (color != null) 'color': color,
        if (groupId != null) 'groupId': groupId,
        'collapsed': collapsed,
        'status': status,
        if (dueDate != null)
          'dueDate': dueDate!.millisecondsSinceEpoch,
        if (scriptCode != null) 'scriptCode': scriptCode,
        if (scriptLanguage != null) 'scriptLanguage': scriptLanguage,
      };

  factory BoardNode.fromJson(Map<String, dynamic> j) => BoardNode(
        id: j['id'].toString(),
        x: (j['x'] as num?)?.toDouble() ?? 0,
        y: (j['y'] as num?)?.toDouble() ?? 0,
        text: (j['text'] ?? '').toString(),
        type: (j['type'] ?? 'task').toString(),
        updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
        deleted: (j['deleted'] ?? false) as bool,
        color: (j['color'] as num?)?.toInt(),
        groupId: j['groupId']?.toString(),
        collapsed: (j['collapsed'] ?? false) as bool,
        status: (j['status'] ?? 'todo').toString(),
        dueDate: j['dueDate'] != null
            ? DateTime.fromMillisecondsSinceEpoch((j['dueDate'] as num).toInt())
            : null,
        scriptCode: j['scriptCode']?.toString(),
        scriptLanguage: j['scriptLanguage']?.toString(),
      );
}

class BoardEdge {
  final String id;
  final String from, to;
  int updatedAt;
  bool deleted;

  BoardEdge({
    required this.id,
    required this.from,
    required this.to,
    required this.updatedAt,
    this.deleted = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'from': from,
        'to': to,
        'updatedAt': updatedAt,
        'deleted': deleted,
      };

  factory BoardEdge.fromJson(Map<String, dynamic> j) => BoardEdge(
        id: j['id'].toString(),
        from: j['from'].toString(),
        to: j['to'].toString(),
        updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
        deleted: (j['deleted'] ?? false) as bool,
      );
}

class BoardDoc {
  final String id;
  String name;
  int updatedAt;
  bool deleted;
  BoardViewMode viewMode;
  List<BoardNode> nodes;
  List<BoardEdge> edges;

  BoardDoc({
    required this.id,
    required this.name,
    required this.updatedAt,
    this.deleted = false,
    this.viewMode = BoardViewMode.board,
    List<BoardNode>? nodes,
    List<BoardEdge>? edges,
  })  : nodes = nodes ?? [],
        edges = edges ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'updatedAt': updatedAt,
        'deleted': deleted,
        'viewMode': viewMode.name,
        'nodes': nodes.map((n) => n.toJson()).toList(),
        'edges': edges.map((e) => e.toJson()).toList(),
      };

  factory BoardDoc.fromJson(Map<String, dynamic> j) => BoardDoc(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? 'Доска').toString(),
        updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
        deleted: (j['deleted'] ?? false) as bool,
        viewMode: BoardViewMode.values.firstWhere(
          (m) => m.name == (j['viewMode'] ?? 'board'),
          orElse: () => BoardViewMode.board,
        ),
        nodes: ((j['nodes'] ?? []) as List)
            .map((e) => BoardNode.fromJson(e as Map<String, dynamic>))
            .toList(),
        edges: ((j['edges'] ?? []) as List)
            .map((e) => BoardEdge.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}