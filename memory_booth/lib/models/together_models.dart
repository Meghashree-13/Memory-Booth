DateTime _readDateTime(dynamic value, {DateTime? fallback}) {
  if (value is DateTime) return value.toLocal();
  if (value is String) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed.toLocal();
  }
  return fallback ?? DateTime.now();
}

class TogetherRoom {
  final String code;
  final String createdBy;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String status;

  const TogetherRoom({
    required this.code,
    required this.createdBy,
    required this.createdAt,
    required this.expiresAt,
    required this.status,
  });

  bool get isClosed => status == 'closed';
  bool get isExpired => DateTime.now().toUtc().isAfter(expiresAt.toUtc());

  factory TogetherRoom.fromMap(Map<String, dynamic> data) {
    final now = DateTime.now();
    return TogetherRoom(
      code: (data['code'] as String?) ?? '',
      createdBy: (data['created_by'] as String?) ?? '',
      createdAt: _readDateTime(data['created_at'], fallback: now),
      expiresAt: _readDateTime(
        data['expires_at'],
        fallback: now.add(const Duration(hours: 24)),
      ),
      status: (data['status'] as String?) ?? 'active',
    );
  }
}

class RoomParticipant {
  final String uid;
  final String name;
  final String role; // 'creator' | 'guest'
  final bool connected;
  final DateTime joinedAt;
  final DateTime lastSeen;
  final List<String> selectedPhotoIds;

  const RoomParticipant({
    required this.uid,
    required this.name,
    required this.role,
    required this.connected,
    required this.joinedAt,
    required this.lastSeen,
    required this.selectedPhotoIds,
  });

  bool get isCreator => role == 'creator';

  bool isOnlineAt(DateTime now) =>
      connected && now.difference(lastSeen).inSeconds < 50;

  factory RoomParticipant.fromMap(Map<String, dynamic> data) {
    final now = DateTime.now();
    final rawSelected = data['selected_photo_ids'];
    return RoomParticipant(
      uid: (data['user_id'] as String?) ?? '',
      name: (data['name'] as String?) ?? 'Guest',
      role: (data['role'] as String?) ?? 'guest',
      connected: (data['connected'] as bool?) ?? false,
      joinedAt: _readDateTime(data['joined_at'], fallback: now),
      lastSeen: _readDateTime(data['last_seen'], fallback: now),
      selectedPhotoIds: rawSelected is List
          ? rawSelected.whereType<String>().toList(growable: false)
          : const <String>[],
    );
  }
}

class RoomPhoto {
  final String id;
  final String roomCode;
  final String uploaderUid;
  final String uploaderName;
  final String storagePath;
  final String filterName;
  final String? captureSessionId;
  final DateTime createdAt;

  const RoomPhoto({
    required this.id,
    required this.roomCode,
    required this.uploaderUid,
    required this.uploaderName,
    required this.storagePath,
    required this.filterName,
    this.captureSessionId,
    required this.createdAt,
  });

  factory RoomPhoto.fromMap(Map<String, dynamic> data) => RoomPhoto(
        id: (data['id'] as String?) ?? '',
        roomCode: (data['room_code'] as String?) ?? '',
        uploaderUid: (data['uploader_uid'] as String?) ?? '',
        uploaderName: (data['uploader_name'] as String?) ?? 'Guest',
        storagePath: (data['storage_path'] as String?) ?? '',
        filterName: (data['filter_name'] as String?) ?? 'Original',
        captureSessionId: data['capture_session_id'] as String?,
        createdAt: _readDateTime(data['created_at']),
      );
}

class RtcSignal {
  final String id;
  final String roomCode;
  final String sessionId;
  final String senderUid;
  final String targetUid;
  final String type; // 'offer' | 'answer' | 'ice' | 'bye'
  final Map<String, dynamic> payload;
  final DateTime createdAt;

  const RtcSignal({
    required this.id,
    required this.roomCode,
    required this.sessionId,
    required this.senderUid,
    required this.targetUid,
    required this.type,
    required this.payload,
    required this.createdAt,
  });

  factory RtcSignal.fromMap(Map<String, dynamic> data) {
    final rawPayload = data['payload'];
    return RtcSignal(
      id: (data['id'] as String?) ?? '',
      roomCode: (data['room_code'] as String?) ?? '',
      sessionId: (data['session_id'] as String?) ?? '',
      senderUid: (data['sender_uid'] as String?) ?? '',
      targetUid: (data['target_uid'] as String?) ?? '',
      type: (data['type'] as String?) ?? '',
      payload: rawPayload is Map
          ? Map<String, dynamic>.from(rawPayload)
          : const <String, dynamic>{},
      createdAt: _readDateTime(data['created_at']),
    );
  }
}

class CaptureGroup {
  final String? sessionId;
  final List<RoomPhoto> photos;
  const CaptureGroup({required this.sessionId, required this.photos});

  bool get isSyncedPair => sessionId != null && photos.length >= 2;
}

/// Groups synced captures that share the same [RoomPhoto.captureSessionId]
/// while preserving chronological order and any solo/legacy uploads.
List<CaptureGroup> groupPhotosByCaptureSession(List<RoomPhoto> photos) {
  final groups = <CaptureGroup>[];
  final bySession = <String, List<RoomPhoto>>{};

  for (final p in photos) {
    final sid = p.captureSessionId;
    if (sid == null || sid.isEmpty) {
      groups.add(CaptureGroup(sessionId: null, photos: <RoomPhoto>[p]));
      continue;
    }
    final existing = bySession[sid];
    if (existing != null) {
      existing.add(p);
    } else {
      final list = <RoomPhoto>[p];
      bySession[sid] = list;
      groups.add(CaptureGroup(sessionId: sid, photos: list));
    }
  }
  return groups;
}
