import 'package:flutter/material.dart';
import '../theme.dart';

class ChipRow extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onTap;
  const ChipRow({super.key, required this.labels, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = ThemeScope.of(context);
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: labels.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final on = i == selected;
          return GestureDetector(
            onTap: () => onTap(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: on ? t.button : t.surface,
                borderRadius: BorderRadius.circular(t.radius.clamp(4.0, 20.0).toDouble()),
                border: Border.all(color: on ? t.button : t.ink.withValues(alpha: 0.25)),
              ),
              child: Text(labels[i],
                  style: t.sans(13, color: on ? t.onButton : t.ink, weight: FontWeight.w600)),
            ),
          );
        },
      ),
    );
  }
}
