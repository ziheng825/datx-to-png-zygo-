import 'package:material_ui/material_ui.dart';

import 'home_page.dart';

void main() {
  runApp(const DatxStudioApp());
}

class DatxStudioApp extends StatelessWidget {
  const DatxStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2F655F);
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.light,
        ).copyWith(
          secondary: const Color(0xFFB76445),
          surface: const Color(0xFFFCFDFC),
          surfaceContainer: const Color(0xFFF2F5F3),
          surfaceContainerLow: const Color(0xFFF7F9F8),
          outlineVariant: const Color(0xFFD8DFDC),
        );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFFF3F6F4),
      fontFamily: 'Microsoft YaHei UI',
    );
    return MaterialApp(
      title: 'DATX Studio',
      debugShowCheckedModeBanner: false,
      theme: base.copyWith(
        textTheme: base.textTheme.apply(
          bodyColor: const Color(0xFF1F2926),
          displayColor: const Color(0xFF17211E),
        ),
        dividerTheme: const DividerThemeData(
          color: Color(0xFFDCE3E0),
          thickness: 1,
          space: 1,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 11,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: Color(0xFFD6DEDA)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: Color(0xFFD6DEDA)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: seed, width: 1.5),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
            textStyle: const TextStyle(
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
            ),
            side: const BorderSide(color: Color(0xFFCDD7D3)),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            textStyle: const TextStyle(letterSpacing: 0),
          ),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? Colors.white
                : const Color(0xFF89928E),
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? seed
                : const Color(0xFFD9DFDC),
          ),
        ),
      ),
      home: const HomePage(),
    );
  }
}
