import 'dart:convert';
import 'package:http/http.dart' as http;

/// Configurable STUN / TURN settings for WebRTC peer connections.
///
/// SECURITY:
/// Never hardcode private TURN usernames/passwords or Supabase `service_role`
/// keys in frontend source files.
///
/// When a network requires TURN (e.g., strict symmetric NAT / mobile carrier),
/// supply short-lived credentials either at build time:
///   `--dart-define=TURN_URL=turn:turn.example.com:3478?transport=udp`
///   `--dart-define=TURN_USERNAME=ephemeral-user`
///   `--dart-define=TURN_CREDENTIAL=ephemeral-pass`
/// or via a backend/Edge Function endpoint returning `{ "iceServers": [...] }`:
///   `--dart-define=TURN_ENDPOINT_URL=https://your-project.supabase.co/functions/v1/turn-credentials`
class WebRtcConfig {
  static const List<String> defaultStunUrls = <String>[
    'stun:stun.l.google.com:19302',
    'stun:stun1.l.google.com:19302',
    'stun:stun2.l.google.com:19302',
  ];

  static const String _turnUrls = String.fromEnvironment('TURN_URL');
  static const String _turnUsername = String.fromEnvironment('TURN_USERNAME');
  static const String _turnCredential = String.fromEnvironment('TURN_CREDENTIAL');
  static const String _turnEndpointUrl = String.fromEnvironment('TURN_ENDPOINT_URL');

  static bool get hasStaticTurn => _turnUrls.trim().isNotEmpty;
  static bool get hasDynamicTurnEndpoint => _turnEndpointUrl.trim().isNotEmpty;

  /// Pure helper for building the `iceServers` list for `RTCPeerConnection`.
  static List<Map<String, dynamic>> buildIceServers({
    List<String> stunUrls = defaultStunUrls,
    String turnUrls = _turnUrls,
    String turnUsername = _turnUsername,
    String turnCredential = _turnCredential,
  }) {
    final servers = <Map<String, dynamic>>[
      {'urls': stunUrls},
    ];

    final parsedTurn = turnUrls
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    if (parsedTurn.isNotEmpty) {
      final entry = <String, dynamic>{'urls': parsedTurn};
      if (turnUsername.isNotEmpty) entry['username'] = turnUsername;
      if (turnCredential.isNotEmpty) entry['credential'] = turnCredential;
      servers.add(entry);
    }
    return servers;
  }

  /// Resolves the `RTCPeerConnection` configuration map, optionally fetching
  /// short-lived TURN credentials from [TURN_ENDPOINT_URL] if configured.
  static Future<Map<String, dynamic>> resolveRtcConfiguration({
    String? bearerToken,
  }) async {
    final servers = buildIceServers();

    if (hasDynamicTurnEndpoint) {
      try {
        final headers = <String, String>{'Accept': 'application/json'};
        if (bearerToken != null && bearerToken.isNotEmpty) {
          headers['Authorization'] = 'Bearer $bearerToken';
        }
        final res = await http
            .get(Uri.parse(_turnEndpointUrl.trim()), headers: headers)
            .timeout(const Duration(seconds: 4));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final body = jsonDecode(res.body);
          if (body is Map && body['iceServers'] is List) {
            final dynamicServers = (body['iceServers'] as List)
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m))
                .toList(growable: false);
            if (dynamicServers.isNotEmpty) {
              return <String, dynamic>{
                'iceServers': <Map<String, dynamic>>[...servers, ...dynamicServers],
                'sdpSemantics': 'unified-plan',
              };
            }
          }
        }
      } catch (_) {
        // Fall back gracefully to STUN / static TURN if dynamic endpoint is unreachable.
      }
    }

    return <String, dynamic>{
      'iceServers': servers,
      'sdpSemantics': 'unified-plan',
    };
  }
}
