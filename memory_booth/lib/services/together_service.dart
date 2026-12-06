import 'dart:math';
import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/together_models.dart';
import '../supabase_config.dart';
import 'room_code.dart';

class RoomException implements Exception {
  final String message;
  const RoomException(this.message);
  @override
  String toString() => message;
}

class TogetherService {
  TogetherService._();
  static final TogetherService instance = TogetherService._();

  static const String bucketName = 'room-photos';
  static const int maxSelectedPerParticipant = 4;

  bool _initialized = false;
  final Map<String, Uint8List> _photoByteCache = {};

  static bool isConfigured() => SupabaseConfig.isConfigured;

  Future<bool> ensureInitialized() async {
    if (!isConfigured()) return false;
    if (!_initialized) {
      await Supabase.initialize(
        url: SupabaseConfig.url,
        publishableKey: SupabaseConfig.anonKey,
      );
      _initialized = true;
    }
    return true;
  }

  SupabaseClient get _client => Supabase.instance.client;

  String? get currentUid =>
      _initialized ? _client.auth.currentUser?.uidOrNull : null;

  String? get currentAccessToken =>
      _initialized ? _client.auth.currentSession?.accessToken : null;

  Future<User> ensureSignedIn() async {
    final ready = await ensureInitialized();
    if (!ready) {
      throw RoomException(
        SupabaseConfig.configurationError ??
            'Supabase is not configured yet. Supply SUPABASE_URL and SUPABASE_ANON_KEY via --dart-define or --dart-define-from-file=.env.',
      );
    }
    final existing = _client.auth.currentUser;
    if (existing != null) return existing;
    final res = await _client.auth.signInAnonymously();
    final user = res.user;
    if (user == null) {
      throw const RoomException('Anonymous sign-in did not return a user.');
    }
    return user;
  }

  Future<TogetherRoom> createRoom({required String displayName}) async {
    await ensureSignedIn();
    final cleanName = displayName.trim().isEmpty ? 'Creator' : displayName.trim();

    for (var attempt = 0; attempt < 6; attempt++) {
      final code = generateRoomCode();
      try {
        final raw = await _client.rpc(
          'create_together_room',
          params: {'p_code': code, 'p_display_name': cleanName},
        );
        return TogetherRoom.fromMap(_asMap(raw));
      } on PostgrestException catch (e) {
        if (e.code == '23505') continue; // Room code collision -> retry
        throw RoomException(e.message);
      }
    }
    throw const RoomException('Could not allocate a unique room code. Please try again.');
  }

  Future<TogetherRoom> joinRoom({
    required String roomCode,
    required String displayName,
  }) async {
    final code = normalizeRoomCode(roomCode);
    if (!isValidRoomCode(code)) {
      throw const RoomException('Enter a valid 6-character room code.');
    }
    await ensureSignedIn();
    final cleanName = displayName.trim().isEmpty ? 'Participant' : displayName.trim();

    try {
      final raw = await _client.rpc(
        'join_together_room',
        params: {'p_code': code, 'p_display_name': cleanName},
      );
      return TogetherRoom.fromMap(_asMap(raw));
    } on PostgrestException catch (e) {
      if (e.message.contains('ROOM_NOT_FOUND')) {
        throw RoomException('Room "$code" was not found. Check the code and try again.');
      }
      if (e.message.contains('ROOM_CLOSED')) {
        throw const RoomException('This Memory Booth room has been closed.');
      }
      if (e.message.contains('ROOM_EXPIRED')) {
        throw const RoomException('This Memory Booth room has expired (24h limit).');
      }
      throw RoomException(e.message);
    }
  }

  Stream<TogetherRoom?> watchRoom(String code) {
    final normalized = normalizeRoomCode(code);
    return _client
        .from('rooms')
        .stream(primaryKey: ['code'])
        .eq('code', normalized)
        .map((rows) => rows.isEmpty ? null : TogetherRoom.fromMap(rows.first));
  }

  Stream<List<RoomParticipant>> watchParticipants(String code) {
    final normalized = normalizeRoomCode(code);
    return _client
        .from('room_participants')
        .stream(primaryKey: ['id'])
        .eq('room_code', normalized)
        .order('joined_at', ascending: true)
        .map((rows) => rows.map(RoomParticipant.fromMap).toList(growable: false));
  }

  Stream<List<RoomPhoto>> watchPhotos(String code) {
    final normalized = normalizeRoomCode(code);
    return _client
        .from('room_photos')
        .stream(primaryKey: ['id'])
        .eq('room_code', normalized)
        .order('created_at', ascending: true)
        .map((rows) => rows.map(RoomPhoto.fromMap).toList(growable: false));
  }

  Stream<List<RtcSignal>> watchSignals(String code) {
    final normalized = normalizeRoomCode(code);
    return _client
        .from('room_signals')
        .stream(primaryKey: ['id'])
        .eq('room_code', normalized)
        .order('created_at', ascending: true)
        .map((rows) => rows.map(RtcSignal.fromMap).toList(growable: false));
  }

  RealtimeChannel createRoomBroadcastChannel(String code) {
    final normalized = normalizeRoomCode(code);
    return _client.channel(
      'together_live:$normalized',
      opts: const RealtimeChannelConfig(self: true, ack: true),
    );
  }

  Future<void> sendSignal({
    required String roomCode,
    required String sessionId,
    required String targetUid,
    required String type,
    required Map<String, dynamic> payload,
  }) async {
    final user = await ensureSignedIn();
    final normalized = normalizeRoomCode(roomCode);
    await _client.from('room_signals').insert({
      'room_code': normalized,
      'session_id': sessionId,
      'sender_uid': user.id,
      'target_uid': targetUid,
      'type': type,
      'payload': payload,
    });
  }

  Future<void> clearOutgoingSignals({required String roomCode}) async {
    final uid = currentUid;
    if (uid == null) return;
    final normalized = normalizeRoomCode(roomCode);
    try {
      await _client
          .from('room_signals')
          .delete()
          .eq('room_code', normalized)
          .eq('sender_uid', uid);
    } catch (_) {}
  }

  Future<void> updatePresence(String code, {required bool connected}) async {
    final uid = currentUid;
    if (uid == null) return;
    final normalized = normalizeRoomCode(code);
    try {
      await _client
          .from('room_participants')
          .update({
            'connected': connected,
            'last_seen': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('room_code', normalized)
          .eq('user_id', uid);
    } catch (_) {}
  }

  Future<List<String>> uploadPhotos({
    required String roomCode,
    required String uploaderName,
    required List<Uint8List> shots,
    required String filterName,
    void Function(int done, int total)? onProgress,
  }) async {
    final user = await ensureSignedIn();
    final code = normalizeRoomCode(roomCode);
    final rng = Random.secure();
    final uploadedIds = <String>[];

    for (var i = 0; i < shots.length; i++) {
      final suffix = List.generate(4, (_) => rng.nextInt(36).toRadixString(36)).join();
      final photoId = '${DateTime.now().millisecondsSinceEpoch}_${i}_$suffix';
      final storagePath = 'rooms/$code/photos/${user.id}_$photoId.png';

      await _client.storage.from(bucketName).uploadBinary(
            storagePath,
            shots[i],
            fileOptions: const FileOptions(
              contentType: 'image/png',
              upsert: false,
            ),
          );

      await _client.from('room_photos').insert({
        'id': photoId,
        'room_code': code,
        'uploader_uid': user.id,
        'uploader_name': uploaderName,
        'storage_path': storagePath,
        'filter_name': filterName,
      });

      _photoByteCache[photoId] = shots[i];
      uploadedIds.add(photoId);
      onProgress?.call(i + 1, shots.length);
    }

    // Auto-select newly uploaded photos if the participant has fewer than 4 selected.
    final row = await _client
        .from('room_participants')
        .select('selected_photo_ids')
        .eq('room_code', code)
        .eq('user_id', user.id)
        .maybeSingle();
    if (row != null) {
      final existing = (row['selected_photo_ids'] as List?)
              ?.whereType<String>()
              .toList() ??
          <String>[];
      if (existing.length < maxSelectedPerParticipant) {
        final next = <String>[...existing];
        for (final id in uploadedIds) {
          if (next.length >= maxSelectedPerParticipant) break;
          if (!next.contains(id)) next.add(id);
        }
        await _client
            .from('room_participants')
            .update({'selected_photo_ids': next})
            .eq('room_code', code)
            .eq('user_id', user.id);
      }
    }

    return uploadedIds;
  }

  /// Uploads a single synchronized capture photo associated with [captureSessionId].
  /// Deterministic photo ID + Postgres unique index guarantee duplicate capture
  /// events cannot create duplicate photo records.
  Future<String> uploadCapturedPhoto({
    required String roomCode,
    required String uploaderName,
    required Uint8List bytes,
    required String filterName,
    required String captureSessionId,
  }) async {
    final user = await ensureSignedIn();
    final code = normalizeRoomCode(roomCode);
    final photoId = '${captureSessionId}_${user.id}';
    final storagePath = 'rooms/$code/photos/${user.id}_$photoId.png';

    await _client.storage.from(bucketName).uploadBinary(
          storagePath,
          bytes,
          fileOptions: const FileOptions(
            contentType: 'image/png',
            upsert: true,
          ),
        );

    try {
      await _client.from('room_photos').insert({
        'id': photoId,
        'room_code': code,
        'uploader_uid': user.id,
        'uploader_name': uploaderName,
        'storage_path': storagePath,
        'filter_name': filterName,
        'capture_session_id': captureSessionId,
      });
    } on PostgrestException catch (e) {
      if (e.code != '23505') rethrow;
      // Duplicate capture trigger for same session & uploader: ignore safely.
    }

    _photoByteCache[photoId] = bytes;

    final row = await _client
        .from('room_participants')
        .select('selected_photo_ids')
        .eq('room_code', code)
        .eq('user_id', user.id)
        .maybeSingle();
    if (row != null) {
      final existing = (row['selected_photo_ids'] as List?)
              ?.whereType<String>()
              .toList() ??
          <String>[];
      if (existing.length < maxSelectedPerParticipant && !existing.contains(photoId)) {
        await _client
            .from('room_participants')
            .update({'selected_photo_ids': <String>[...existing, photoId]})
            .eq('room_code', code)
            .eq('user_id', user.id);
      }
    }

    return photoId;
  }

  Future<void> setSelectedPhotoIds({
    required String roomCode,
    required List<String> photoIds,
  }) async {
    final user = await ensureSignedIn();
    final code = normalizeRoomCode(roomCode);
    final clamped = photoIds.take(maxSelectedPerParticipant).toList(growable: false);
    await _client
        .from('room_participants')
        .update({
          'selected_photo_ids': clamped,
          'last_seen': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('room_code', code)
        .eq('user_id', user.id);
  }

  Future<void> togglePhotoSelection({
    required String roomCode,
    required String photoId,
    required List<String> currentSelected,
  }) async {
    final next = List<String>.from(currentSelected);
    if (next.contains(photoId)) {
      next.remove(photoId);
    } else {
      if (next.length >= maxSelectedPerParticipant) {
        throw const RoomException(
          'You can select up to $maxSelectedPerParticipant photos. Tap one to deselect first.',
        );
      }
      next.add(photoId);
    }
    await setSelectedPhotoIds(roomCode: roomCode, photoIds: next);
  }

  Future<Uint8List> downloadPhotoBytes(RoomPhoto photo) async {
    final cached = _photoByteCache[photo.id];
    if (cached != null) return cached;

    await ensureSignedIn();
    final bytes = await _client.storage.from(bucketName).download(photo.storagePath);
    _photoByteCache[photo.id] = bytes;
    return bytes;
  }

  Future<void> deletePhoto(RoomPhoto photo) async {
    final user = await ensureSignedIn();
    if (photo.uploaderUid != user.id) {
      throw const RoomException('You can only delete photos you uploaded.');
    }
    try {
      await _client.storage.from(bucketName).remove([photo.storagePath]);
    } catch (_) {}
    await _client.from('room_photos').delete().eq('id', photo.id);
    _photoByteCache.remove(photo.id);

    final row = await _client
        .from('room_participants')
        .select('selected_photo_ids')
        .eq('room_code', photo.roomCode)
        .eq('user_id', user.id)
        .maybeSingle();
    if (row != null) {
      final selected = (row['selected_photo_ids'] as List?)
              ?.whereType<String>()
              .toList() ??
          const <String>[];
      if (selected.contains(photo.id)) {
        await _client
            .from('room_participants')
            .update({
              'selected_photo_ids': selected.where((id) => id != photo.id).toList(),
            })
            .eq('room_code', photo.roomCode)
            .eq('user_id', user.id);
      }
    }
  }

  Future<void> closeAndCleanupRoom(String roomCode) async {
    await ensureSignedIn();
    final code = normalizeRoomCode(roomCode);
    final rows = await _client
        .from('room_photos')
        .select('id, storage_path')
        .eq('room_code', code);

    final paths = <String>[];
    for (final r in rows) {
      final id = r['id'] as String?;
      final path = r['storage_path'] as String?;
      if (id != null) _photoByteCache.remove(id);
      if (path != null && path.isNotEmpty) paths.add(path);
    }

    // Delete Storage objects before deleting the room row so Storage RLS still sees created_by.
    if (paths.isNotEmpty) {
      try {
        await _client.storage.from(bucketName).remove(paths);
      } catch (_) {}
    }

    // Cascades to room_participants and room_photos.
    await _client.from('rooms').delete().eq('code', code);
  }

  Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is List && raw.isNotEmpty && raw.first is Map) {
      return Map<String, dynamic>.from(raw.first as Map);
    }
    throw const RoomException('Unexpected server response.');
  }
}

extension on User {
  String get uidOrNull => id;
}
