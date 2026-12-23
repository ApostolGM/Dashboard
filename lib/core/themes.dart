import 'package:flutter/material.dart';
import 'models.dart';

const defaultTheme = BoardTheme(
  id: 'default',
  name: 'Обычная',
  types: [
    NodeTypeDef(key: 'root', label: 'Автор', color: Color(0xFF9AA0AA), icon: Icons.person_outline_rounded, isRoot: true),
    NodeTypeDef(key: 'idea', label: 'Идея', color: Color(0xFF7FA69C), icon: Icons.lightbulb_outline_rounded),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFF8FA982), icon: Icons.check_box_outlined),
  ],
);

const developerTheme = BoardTheme(
  id: 'developer',
  name: 'Разработчик',
  types: [
    NodeTypeDef(key: 'object', label: 'Объект', color: Color(0xFF9AA0AA), icon: Icons.view_in_ar_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Функция', color: Color(0xFF7F95AD), icon: Icons.code_rounded),
    NodeTypeDef(key: 'mechanic', label: 'Механика', color: Color(0xFF8FA982), icon: Icons.build_outlined),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFB09A84), icon: Icons.task_alt_rounded),
  ],
);

const designerTheme = BoardTheme(
  id: 'designer',
  name: 'Дизайнер',
  types: [
    NodeTypeDef(key: 'object', label: 'Объект', color: Color(0xFF9AA0AA), icon: Icons.view_in_ar_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Функция', color: Color(0xFF7F95AD), icon: Icons.brush_outlined),
    NodeTypeDef(key: 'mechanic', label: 'Механика', color: Color(0xFF8FA982), icon: Icons.widgets_outlined),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFB09A84), icon: Icons.task_alt_rounded),
  ],
);

const studyTheme = BoardTheme(
  id: 'study',
  name: 'Учёба',
  types: [
    NodeTypeDef(key: 'object', label: 'Тема', color: Color(0xFF9AA0AA), icon: Icons.menu_book_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Глава', color: Color(0xFF7F95AD), icon: Icons.code_rounded),
    NodeTypeDef(key: 'mechanic', label: 'Понятие', color: Color(0xFF8FA982), icon: Icons.lightbulb_outline_rounded),
    NodeTypeDef(key: 'task', label: 'Задание', color: Color(0xFFB09A84), icon: Icons.edit_outlined),
  ],
);

const projectTheme = BoardTheme(
  id: 'project',
  name: 'Проект',
  types: [
    NodeTypeDef(key: 'object', label: 'Цель', color: Color(0xFF9AA0AA), icon: Icons.flag_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Этап', color: Color(0xFF7F95AD), icon: Icons.route_outlined),
    NodeTypeDef(key: 'mechanic', label: 'Ресурс', color: Color(0xFF8FA982), icon: Icons.inventory_2_outlined),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFB09A84), icon: Icons.task_alt_rounded),
  ],
);

const allThemes = [defaultTheme, developerTheme, designerTheme, studyTheme, projectTheme];