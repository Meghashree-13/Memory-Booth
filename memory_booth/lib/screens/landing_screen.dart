import 'package:flutter/material.dart';
import '../config.dart';
import '../main.dart' show fadeRoute;
import '../services/room_code.dart';
import '../theme.dart';
import '../widgets/theme_picker.dart';
import 'booth_screen.dart';
import 'together_screen.dart';

class LandingScreen extends StatefulWidget {
  const LandingScreen({super.key});
  @override
  State<LandingScreen> createState() => _LandingScreenState();
}

class _LandingScreenState extends State<LandingScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 14))..repeat();

  @override
  void initState() {
    super.initState();
    final invitedCode = extractRoomCodeFromUri(Uri.base);
    if (invitedCode != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).push(
          fadeRoute(TogetherScreen(initialRoomCode: invitedCode)),
        );
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeScope.of(context);
    final floaters = [for (var i = 0; i < 10; i++) t.floaters[i % t.floaters.length]];

    return Scaffold(
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [t.bgTop, t.bgBottom],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: LayoutBuilder(builder: (context, box) {
                  return AnimatedBuilder(
                    animation: _c,
                    builder: (_, _) => Stack(
                      children: [
                        for (var i = 0; i < floaters.length; i++)
                          Positioned(
                            left: (box.maxWidth - 30) * ((i * 0.137 + 0.05) % 1.0),
                            top: box.maxHeight * (1.1 - ((_c.value + i / floaters.length) % 1.0) * 1.3),
                            child: Opacity(
                              opacity: 0.5,
                              child: Text(floaters[i], style: TextStyle(fontSize: 22.0 + (i % 3) * 8)),
                            ),
                          ),
                      ],
                    ),
                  );
                }),
              ),
            ),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, child) => Opacity(
                        opacity: v,
                        child: Transform.translate(offset: Offset(0, 24 * (1 - v)), child: child),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              border: Border.all(color: t.ink.withValues(alpha: 0.5)),
                              borderRadius: BorderRadius.circular(t.radius > 10 ? 6.0 : 0.0),
                            ),
                            child: Text(t.ticket, style: t.sans(11, weight: FontWeight.w700, spacing: 3)),
                          ),
                          const SizedBox(height: 26),
                          Text(t.title,
                              textAlign: TextAlign.center,
                              style: t.serif(44, style: t.captionItalic ? FontStyle.italic : null)),
                          const SizedBox(height: 6),
                          Text(appTagline,
                              textAlign: TextAlign.center,
                              style: t.serif(20, weight: FontWeight.w600, style: FontStyle.italic)),
                          const SizedBox(height: 16),
                          Text(landingDescription,
                              textAlign: TextAlign.center,
                              style: t.sans(15, color: t.ink.withValues(alpha: 0.85)).copyWith(height: 1.6)),
                          const SizedBox(height: 8),
                          Text(appSupportingText,
                              textAlign: TextAlign.center,
                              style: t.sans(12.5,
                                  color: t.ink.withValues(alpha: 0.7), weight: FontWeight.w600, spacing: 0.4)),
                          const SizedBox(height: 28),
                          _ModeCard(
                            primary: true,
                            emoji: '🎞️',
                            title: 'Together Booth',
                            subtitle: 'Two cameras · shared room · one memory strip',
                            onTap: () => Navigator.of(context).push(fadeRoute(const TogetherScreen())),
                          ),
                          const SizedBox(height: 12),
                          _ModeCard(
                            primary: false,
                            emoji: '📸',
                            title: 'Individual Booth',
                            subtitle: '4 photos · filters & frames · memory strip',
                            onTap: () => Navigator.of(context).push(fadeRoute(const BoothScreen())),
                          ),
                          const SizedBox(height: 28),
                          Text('BOOTH THEME', style: t.sans(11, weight: FontWeight.w700, spacing: 3)),
                          const SizedBox(height: 10),
                          const ThemePicker(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeCard extends StatefulWidget {
  final bool primary;
  final String emoji, title, subtitle;
  final VoidCallback onTap;
  const _ModeCard({
    required this.primary,
    required this.emoji,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  @override
  State<_ModeCard> createState() => _ModeCardState();
}

class _ModeCardState extends State<_ModeCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = ThemeScope.of(context);
    final p = widget.primary;
    final fg = p ? t.onButton : t.ink;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.03 : 1,
          duration: const Duration(milliseconds: 160),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 22, vertical: p ? 22 : 16),
            decoration: BoxDecoration(
              color: p ? t.button : t.surface,
              borderRadius: BorderRadius.circular(t.radius.clamp(4.0, 32.0).toDouble()),
              border: Border.all(color: p ? t.button : t.boothBorder.withValues(alpha: 0.4), width: p ? 0 : 1.5),
              boxShadow: [
                BoxShadow(
                  color: (p ? t.button : t.ink).withValues(alpha: p ? 0.35 : 0.1),
                  blurRadius: p ? 26 : 14,
                  offset: Offset(0, p ? 12 : 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Text(widget.emoji, style: TextStyle(fontSize: p ? 34 : 26)),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.title, style: t.serif(p ? 22 : 18, color: fg, weight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(widget.subtitle, style: t.sans(12.5, color: fg.withValues(alpha: 0.8))),
                    ],
                  ),
                ),
                Icon(Icons.arrow_forward_rounded, color: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
