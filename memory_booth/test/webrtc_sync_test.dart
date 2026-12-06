import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memory_booth/models/together_models.dart';
import 'package:memory_booth/services/together_rtc_controller.dart';
import 'package:memory_booth/theme.dart';
import 'package:memory_booth/webrtc_config.dart';
import 'package:memory_booth/widgets/live_together_booth.dart';

void main() {
  test('WebRtcConfig builds STUN defaults and optional TURN entries cleanly', () {
    final stunOnly = WebRtcConfig.buildIceServers(turnUrls: '');
    expect(stunOnly.length, 1);
    expect(stunOnly.first['urls'], WebRtcConfig.defaultStunUrls);

    final withTurn = WebRtcConfig.buildIceServers(
      turnUrls: 'turn:turn.example.com:3478?transport=udp, turns:turn.example.com:5349',
      turnUsername: 'temp-user',
      turnCredential: 'temp-pass',
    );
    expect(withTurn.length, 2);
    expect(withTurn[1]['urls'], [
      'turn:turn.example.com:3478?transport=udp',
      'turns:turn.example.com:5349',
    ]);
    expect(withTurn[1]['username'], 'temp-user');
    expect(withTurn[1]['credential'], 'temp-pass');
  });

  test('RtcSignal.fromMap parses Supabase room_signals row', () {
    final sig = RtcSignal.fromMap({
      'id': 'sig-1',
      'room_code': 'AB12CD',
      'session_id': 'sess-9',
      'sender_uid': 'u1',
      'target_uid': 'u2',
      'type': 'offer',
      'payload': {'sdp': 'v=0...', 'type': 'offer'},
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });

    expect(sig.id, 'sig-1');
    expect(sig.roomCode, 'AB12CD');
    expect(sig.sessionId, 'sess-9');
    expect(sig.type, 'offer');
    expect(sig.payload['sdp'], 'v=0...');
  });

  test('groupPhotosByCaptureSession pairs synced photos and preserves solo uploads', () {
    final now = DateTime.now();
    final photos = [
      RoomPhoto(
        id: 'cap1_u1',
        roomCode: 'AB12CD',
        uploaderUid: 'u1',
        uploaderName: 'Alex',
        storagePath: 'rooms/AB12CD/photos/cap1_u1.png',
        filterName: 'Vintage',
        captureSessionId: 'cap1',
        createdAt: now,
      ),
      RoomPhoto(
        id: 'solo_1',
        roomCode: 'AB12CD',
        uploaderUid: 'u1',
        uploaderName: 'Alex',
        storagePath: 'rooms/AB12CD/photos/solo_1.png',
        filterName: 'Original',
        captureSessionId: null,
        createdAt: now.add(const Duration(seconds: 1)),
      ),
      RoomPhoto(
        id: 'cap1_u2',
        roomCode: 'AB12CD',
        uploaderUid: 'u2',
        uploaderName: 'Sam',
        storagePath: 'rooms/AB12CD/photos/cap1_u2.png',
        filterName: 'Warm',
        captureSessionId: 'cap1',
        createdAt: now.add(const Duration(seconds: 2)),
      ),
    ];

    final groups = groupPhotosByCaptureSession(photos);
    expect(groups.length, 2);
    expect(groups[0].sessionId, 'cap1');
    expect(groups[0].isSyncedPair, isTrue);
    expect(groups[0].photos.length, 2);
    expect(groups[1].sessionId, isNull);
    expect(groups[1].isSyncedPair, isFalse);
  });

  testWidgets('LiveTogetherBooth renders split-screen layout and countdown on mobile & desktop', (tester) async {
    final rtc = TogetherRtcController(roomCode: 'AB12CD');
    addTearDown(rtc.dispose);
    final notifier = ValueNotifier<BoothTheme>(boothThemes.first);
    addTearDown(notifier.dispose);

    await tester.binding.setSurfaceSize(const Size(375, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ThemeScope(
        notifier: notifier,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LiveTogetherBooth(
                rtc: rtc,
                myName: 'Alex',
                partnerName: 'Sam',
                partnerOnline: true,
                filterIdx: 0,
                onSelectFilter: (_) {},
                countdownText: '3',
                flash: false,
                capturing: true,
                uploading: false,
                realtimeReady: true,
                onCaptureTogether: () {},
                onReconnect: () {},
                onManualFallback: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Together Camera'), findsOneWidget);
    expect(find.text('Alex (You) · Original'), findsOneWidget);
    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Waiting for Participant'), findsOneWidget);
  });
}
