import 'package:material_ui/material_ui.dart';

class AppTheme {
  static const primaryColor = Color(0xFF00695C);
  static const backgroundColor = Color(0xFFF5F8F7);
  static const surfaceColor = Color(0xFFFFFFFF);

  static final light = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: primaryColor,
      primary: primaryColor,
      surface: surfaceColor,
    ),
    scaffoldBackgroundColor: backgroundColor,
  );
}
