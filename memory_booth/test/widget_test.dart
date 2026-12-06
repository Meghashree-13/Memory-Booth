import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:memory_booth/main.dart';
import 'package:memory_booth/theme.dart';
import 'package:memory_booth/widgets/theme_picker.dart';

void main() {
  testWidgets('Landing screen renders Memory Booth identity and themes preserved', (WidgetTester tester) async {
    await tester.pumpWidget(const BoothApp());
    await tester.pump();

    expect(find.text('Memory Booth'), findsOneWidget);
    expect(find.text('A little space to capture big memories.'), findsOneWidget);
    expect(find.text('Together Booth'), findsOneWidget);
    expect(find.text('Individual Booth'), findsOneWidget);
    expect(find.byType(ThemePicker), findsOneWidget);
    expect(boothThemes.length, 4);
    expect(find.text(boothThemes.first.name), findsOneWidget);

    await tester.ensureVisible(find.byType(ThemePicker));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.drag(
      find.descendant(
        of: find.byType(ThemePicker),
        matching: find.byType(Scrollable),
      ),
      const Offset(-400, 0),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(boothThemes.last.name), findsOneWidget);
  });

  testWidgets('Together Booth opens Create and Join options', (WidgetTester tester) async {
    await tester.pumpWidget(const BoothApp());
    await tester.pump();

    await tester.tap(find.text('Together Booth'));
    await tester.pumpAndSettle();

    expect(find.text('Create a Private Room'), findsOneWidget);
    expect(find.text('Create a Room'), findsOneWidget);
    expect(find.text('Enter Room Code'), findsOneWidget);
    expect(find.text('Join a Room'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });
}
