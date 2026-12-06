import 'package:flutter/material.dart';
import '../theme.dart';

/// Row of theme swatches. Selecting one changes the theme for the whole app.
class ThemePicker extends StatelessWidget {
  const ThemePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final current = ThemeScope.of(context);
    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: boothThemes.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final th = boothThemes[i];
          final on = th.id == current.id;
          return GestureDetector(
            onTap: () => ThemeScope.set(context, th),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              decoration: BoxDecoration(
                color: current.surface,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: on ? current.button : current.ink.withValues(alpha: 0.2), width: on ? 2.5 : 1),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // swatch previews the theme's own colours
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [th.bgTop, th.bgBottom],
                      ),
                      border: Border.all(color: th.boothBorder, width: 2),
                    ),
                    child: Text(th.emoji, style: const TextStyle(fontSize: 14)),
                  ),
                  const SizedBox(width: 8),
                  Text(th.name, style: current.sans(13, weight: FontWeight.w700)),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
