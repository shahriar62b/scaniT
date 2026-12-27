import 'package:material_ui/material_ui.dart';

import '../features/library/library_screen.dart';
import '../features/lock/lock_gate.dart';

class ScanitApp extends StatelessWidget {
  const ScanitApp({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
          colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF00696B), brightness: brightness),
        );
    return MaterialApp(
      title: 'scaniT',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      builder: (_, child) => LockGate(child: child!),
      home: const LibraryScreen(),
    );
  }
}
