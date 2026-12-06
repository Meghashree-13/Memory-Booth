import 'package:flutter_test/flutter_test.dart';
import 'package:memory_booth/models/together_models.dart';
import 'package:memory_booth/supabase_config.dart';

void main() {
  test('SupabaseConfig validates URL/key formats and returns clear diagnostic messages', () {
    expect(
      SupabaseConfig.isValidConfig(
        'https://example-project.supabase.co',
        'sb_publishable_example_key',
      ),
      isTrue,
    );
    expect(
      SupabaseConfig.validateConfig(
        'https://example-project.supabase.co',
        'sb_publishable_example_key',
      ),
      isNull,
    );
    expect(
      SupabaseConfig.validateConfig('', ''),
      contains('SUPABASE_URL'),
    );
    expect(
      SupabaseConfig.validateConfig(
        'http://example-project.supabase.co',
        'sb_publishable_example_key',
      ),
      contains('HTTPS'),
    );
    expect(
      SupabaseConfig.validateConfig(
        'https://example-project.supabase.co/rest/v1/',
        'sb_publishable_example_key',
      ),
      contains('/rest/v1/'),
    );
    expect(
      SupabaseConfig.validateConfig(
        'https://your-project-ref.supabase.co',
        'your-publishable-or-anon-key',
      ),
      contains('placeholder'),
    );
    expect(
      SupabaseConfig.validateConfig(
        'https://example-project.supabase.co',
        'sb_secret_should_never_be_in_frontend',
      ),
      contains('sb_secret_'),
    );
  });

  test('TogetherRoom.fromMap parses Supabase row fields', () {
    final future = DateTime.now().toUtc().add(const Duration(hours: 12));
    final room = TogetherRoom.fromMap({
      'code': 'K9M2P4',
      'created_by': 'user-1',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'expires_at': future.toIso8601String(),
      'status': 'active',
    });

    expect(room.code, 'K9M2P4');
    expect(room.createdBy, 'user-1');
    expect(room.isClosed, isFalse);
    expect(room.isExpired, isFalse);
  });

  test('TogetherRoom expiry validation respects UTC timestamps and past dates', () {
    final futureRoom = TogetherRoom.fromMap({
      'code': 'FUT123',
      'created_by': 'user-1',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'expires_at': DateTime.now().toUtc().add(const Duration(hours: 24)).toIso8601String(),
      'status': 'active',
    });
    expect(futureRoom.isExpired, isFalse);
    expect(futureRoom.isClosed, isFalse);

    final pastRoom = TogetherRoom.fromMap({
      'code': 'EXP123',
      'created_by': 'user-1',
      'created_at': DateTime.now().toUtc().subtract(const Duration(hours: 25)).toIso8601String(),
      'expires_at': DateTime.now().toUtc().subtract(const Duration(hours: 1)).toIso8601String(),
      'status': 'active',
    });
    expect(pastRoom.isExpired, isTrue);

    final closedRoom = TogetherRoom.fromMap({
      'code': 'CLS123',
      'created_by': 'user-1',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'expires_at': DateTime.now().toUtc().add(const Duration(hours: 24)).toIso8601String(),
      'status': 'closed',
    });
    expect(closedRoom.isClosed, isTrue);
  });

  test('RoomParticipant.fromMap parses online status and selected photo IDs', () {
    final now = DateTime.now().toUtc();
    final participant = RoomParticipant.fromMap({
      'user_id': 'user-2',
      'name': 'Alex',
      'role': 'guest',
      'connected': true,
      'joined_at': now.toIso8601String(),
      'last_seen': now.toIso8601String(),
      'selected_photo_ids': ['p1', 'p2'],
    });

    expect(participant.uid, 'user-2');
    expect(participant.name, 'Alex');
    expect(participant.isCreator, isFalse);
    expect(participant.isOnlineAt(DateTime.now()), isTrue);
    expect(participant.selectedPhotoIds, ['p1', 'p2']);
  });

  test('RoomPhoto.fromMap parses Supabase photo metadata', () {
    final photo = RoomPhoto.fromMap({
      'id': 'photo-1',
      'room_code': 'K9M2P4',
      'uploader_uid': 'user-1',
      'uploader_name': 'Sam',
      'storage_path': 'rooms/K9M2P4/photos/user-1_photo-1.png',
      'filter_name': 'Vintage',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });

    expect(photo.id, 'photo-1');
    expect(photo.roomCode, 'K9M2P4');
    expect(photo.uploaderName, 'Sam');
    expect(photo.filterName, 'Vintage');
    expect(photo.storagePath, 'rooms/K9M2P4/photos/user-1_photo-1.png');
  });
}
