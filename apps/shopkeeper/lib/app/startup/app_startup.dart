import 'package:material_ui/material_ui.dart';

import '../../main.dart';
import '../../core/theme/app_theme.dart';
import 'startup_screen.dart';
import '../app.dart';
import 'renewal_lifecycle.dart';

class AppStartup extends StatefulWidget {
  const AppStartup({super.key});

  @override
  State<AppStartup> createState() => _AppStartupState();
}

class _AppStartupState extends State<AppStartup> {
  late Future<void> _initialization;

  @override
  void initState() {
    super.initState();
    _initialization = _initializeAfterFirstFrame();
  }

  // Render the initial lightweight screen before starting plugin/session I/O.
  Future<void> _initializeAfterFirstFrame() async {
    await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
    if (!mounted) return;
    await initializeApp();
  }

  void _retry() {
    setState(() {
      _initialization = initializeApp();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _initialization,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError) {
          return const RenewalLifecycle(child: PaintShopApp());
        }

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          home: StartupScreen(hasError: snapshot.hasError, onRetry: _retry),
        );
      },
    );
  }
}
