import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';
import 'router/app_router.dart';
import '../features/auth/presentation/admin_gate.dart';

class PaintShopApp extends StatelessWidget {
  const PaintShopApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Paint Shop Lite Admin',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      routerConfig: appRouter,
      builder: (context, child) =>
          AdminGate(child: child ?? const SizedBox.shrink()),
    );
  }
}
