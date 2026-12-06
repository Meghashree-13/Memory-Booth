import 'dart:math';

const _roomAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
final _roomRegex = RegExp(r'^[A-Z0-9]{6}$');

/// Generates a cryptographically random 6-character alphanumeric room code
/// using an unambiguous uppercase alphabet (excluding 0/O and 1/I).
String generateRoomCode([Random? random]) {
  final rng = random ?? Random.secure();
  return List.generate(
    6,
    (_) => _roomAlphabet[rng.nextInt(_roomAlphabet.length)],
  ).join();
}

/// Normalizes user-entered room codes (trims whitespace/dashes and uppercases).
String normalizeRoomCode(String raw) =>
    raw.trim().toUpperCase().replaceAll(RegExp(r'[\s-]+'), '');

/// Validates that [code] is a 6-character alphanumeric room code.
bool isValidRoomCode(String code) => _roomRegex.hasMatch(normalizeRoomCode(code));

/// Builds a shareable URL containing `?room=<CODE>`.
String buildRoomShareUrl(String roomCode, {Uri? baseUri}) {
  final base = baseUri ?? Uri.base;
  final normalized = normalizeRoomCode(roomCode);
  if (base.scheme != 'http' && base.scheme != 'https') {
    return '?room=$normalized';
  }
  final params = Map<String, String>.from(base.queryParameters);
  params['room'] = normalized;
  return base.removeFragment().replace(queryParameters: params).toString();
}

/// Extracts a valid room code from `?room=...` in [uri], or returns null.
String? extractRoomCodeFromUri(Uri uri) {
  final raw = uri.queryParameters['room'];
  if (raw == null || raw.isEmpty) return null;
  final normalized = normalizeRoomCode(raw);
  return isValidRoomCode(normalized) ? normalized : null;
}
