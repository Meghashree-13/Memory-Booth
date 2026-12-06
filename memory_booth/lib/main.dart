import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'screens/landing_screen.dart';
import 'services/together_service.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await TogetherService.instance.ensureInitialized();
  } catch (_) {}
  // Preload the default fonts so the welcome screen doesn't flash fallback text.
  // Capped at 1.5s so a slow network can never hold up the app.
  final t = boothThemes.first;
  try {
    await GoogleFonts.pendingFonts([t.serif(20), t.sans(14)]).timeout(const Duration(milliseconds: 1500));
  } catch (_) {}
  runApp(const BoothApp());
}

class BoothApp extends StatefulWidget {
  const BoothApp({super.key});
  @override
  State<BoothApp> createState() => _BoothAppState();
}

class _BoothAppState extends State<BoothApp> {
  final _theme = ValueNotifier<BoothTheme>(boothThemes.first);

  @override
  void dispose() {
    _theme.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ThemeScope(notifier: _theme, child: const _Shell());
}

class _Shell extends StatelessWidget {
  const _Shell();
  @override
  Widget build(BuildContext context) {
    final t = ThemeScope.of(context); // rebuilds MaterialApp when the theme changes
    return MaterialApp(
      title: 'Memory Booth',
      debugShowCheckedModeBanner: false,
      theme: t.materialTheme(),
      home: const LandingScreen(),
    );
  }
}

Route<T> fadeRoute<T>(Widget page) => PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, anim, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: child,
      ),
    );
