import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:memory_booth/booth_data.dart';
import 'package:memory_booth/filter_processor.dart';

void main() {
  test('Required filters are present with valid CSS and names', () {
    final names = filters.map((f) => f.name).toList();
    expect(
      names,
      containsAll(<String>[
        'Original',
        'Vintage',
        'Black & White',
        'Warm',
        'Soft',
        'Retro',
      ]),
    );
    for (final f in filters) {
      expect(f.cssFilter, isNotEmpty);
    }
  });

  test('Original filter leaves pixels untouched', () {
    final original = filters.firstWhere((f) => f.name == 'Original');
    final rgba = Uint8List.fromList([120, 80, 40, 255, 200, 150, 90, 255]);
    final out = applyFilterToRgbaPixels(Uint8List.fromList(rgba), 2, 1, original);
    expect(out, equals(rgba));
  });

  test('Black & White produces neutral grayscale pixels', () {
    final bw = filters.firstWhere((f) => f.name == 'Black & White');
    final rgba = Uint8List.fromList([200, 100, 50, 255]);
    final out = applyFilterToRgbaPixels(rgba, 1, 1, bw);
    expect(out[0], equals(out[1]));
    expect(out[1], equals(out[2]));
    expect(out[3], equals(255));
  });

  test('Warm filter boosts red relative to blue', () {
    final warm = filters.firstWhere((f) => f.name == 'Warm');
    final rgba = Uint8List.fromList([120, 120, 120, 255]);
    final out = applyFilterToRgbaPixels(rgba, 1, 1, warm);
    expect(out[0], greaterThan(out[2]));
  });

  test('Vintage, Soft, and Retro filters actually transform pixel values', () {
    final sample = Uint8List.fromList([100, 130, 160, 255, 80, 90, 110, 255]);
    for (final name in ['Vintage', 'Soft', 'Retro']) {
      final f = filters.firstWhere((flt) => flt.name == name);
      final out = applyFilterToRgbaPixels(Uint8List.fromList(sample), 2, 1, f);
      expect(out, isNot(equals(sample)), reason: '$name should modify pixels');
    }
  });
}
