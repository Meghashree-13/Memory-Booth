import 'package:flutter_test/flutter_test.dart';
import 'package:memory_booth/services/room_code.dart';

void main() {
  test('generateRoomCode produces valid 6-character alphanumeric codes', () {
    for (var i = 0; i < 20; i++) {
      final code = generateRoomCode();
      expect(code.length, 6);
      expect(isValidRoomCode(code), isTrue);
    }
  });

  test('normalizeRoomCode and isValidRoomCode handle user input', () {
    expect(normalizeRoomCode(' ab-c12 3 '), 'ABC123');
    expect(isValidRoomCode('a7k9m2'), isTrue);
    expect(isValidRoomCode('ABC12'), isFalse);
    expect(isValidRoomCode('ABC12!'), isFalse);
  });

  test('buildRoomShareUrl and extractRoomCodeFromUri round-trip cleanly', () {
    final base = Uri.parse('https://booth.example.com/app');
    final url = buildRoomShareUrl('k9m2p4', baseUri: base);
    expect(url, 'https://booth.example.com/app?room=K9M2P4');
    expect(extractRoomCodeFromUri(Uri.parse(url)), 'K9M2P4');
    expect(extractRoomCodeFromUri(Uri.parse('https://booth.example.com/app?room=bad')), isNull);
  });
}
