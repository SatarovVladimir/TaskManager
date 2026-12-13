import 'package:flutter/material.dart';

import 'screens/workspace_home_screen.dart';

const _forest = Color(0xFF24543F);
const _paper = Color(0xFFF3F6F1);
const _ink = Color(0xFF1D2925);

class OfficeTaskTrackerApp extends StatelessWidget {
  const OfficeTaskTrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Смена',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: _forest, surface: _paper),
        scaffoldBackgroundColor: _paper,
        textTheme: Typography.material2021().black.apply(bodyColor: _ink),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Color(0xFFDCE4DC)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Color(0xFFDCE4DC)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: _forest, width: 1.5),
          ),
        ),
      ),
      home: const WorkspaceHomeScreen(),
    );
  }
}
