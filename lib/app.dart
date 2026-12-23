import 'package:flutter/material.dart';
import 'features/board/board_screen.dart';

class BoardApp extends StatelessWidget {
  const BoardApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF5A5A5A),
      brightness: Brightness.dark,
    ).copyWith(
      surface: const Color(0xFF1B1D22),
      onSurface: const Color(0xFFE6E8EC),
      primary: const Color(0xFF9EA4AE),
    );

    return MaterialApp(
      title: 'Vibe Desc',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFF15161A),
        dialogTheme: const DialogThemeData(
          backgroundColor: Color(0xFF22252C),
        ),
      ),
      home: const BoardScreen(),
    );
  }
}