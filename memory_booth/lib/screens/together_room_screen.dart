import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../booth_data.dart';
import '../main.dart' show fadeRoute;
import '../models/together_models.dart';
import '../services/room_code.dart';
import '../services/together_rtc_controller.dart';
import '../services/together_service.dart';
import '../strip_composer.dart';
import '../theme.dart';
import '../widgets/live_together_booth.dart';
import '../widgets/theme_picker.dart';
import 'booth_screen.dart';
import 'result_screen.dart';

class TogetherRoomScreen extends StatefulWidget {
  final String roomCode;
  final TogetherRoom? initialRoom;
  const TogetherRoomScreen({
    super.key,
    required this.roomCode,
    this.initialRoom,
  });

  @override
  State<TogetherRoomScreen> createState() => _TogetherRoomScreenState();
}

class _TogetherRoomScreenState extends State<TogetherRoomScreen> {
  final _service = TogetherService.instance;
  late final TogetherRtcController _rtc = TogetherRtcController(roomCode: widget.roomCode);

  Timer? _heartbeat;
  RealtimeChannel? _broadcastChannel;
  bool _realtimeReady = false;
  String? _realtimeError;

  bool _uploading = false;
  int _uploadDone = 0;
  int _uploadTotal = 0;
  bool _buildingStrip = false;

  int _filterIdx = 0;
  bool _capturing = false;
  String? _countdownText;
  bool _flash = false;
  String? _activeCaptureSessionId;
  final Set<String> _handledCaptureSessions = {};

  String? _lastSyncedPartnerUid;
  bool _partnerCurrentlyOnline = false;
  String _myDisplayName = 'You';

  final Map<String, Future<Uint8List>> _photoFutures = {};

  Future<Uint8List> _photoBytesFuture(RoomPhoto photo) =>
      _photoFutures.putIfAbsent(photo.id, () => _service.downloadPhotoBytes(photo));

  late final Stream<TogetherRoom?> _roomStream = _service.watchRoom(widget.roomCode);
  late final Stream<List<RoomParticipant>> _participantsStream =
      _service.watchParticipants(widget.roomCode);
  late final Stream<List<RoomPhoto>> _photosStream = _service.watchPhotos(widget.roomCode);

  @override
  void initState() {
    super.initState();
    _service.updatePresence(widget.roomCode, connected: true);
    _heartbeat = Timer.periodic(const Duration(seconds: 15), (_) {
      _service.updatePresence(widget.roomCode, connected: true);
      if (mounted) setState(() {}); // refresh online/offline indicator timestamps
    });
    _initLiveSession();
  }

  Future<void> _initLiveSession() async {
    final uid = _service.currentUid;
    if (uid != null) {
      await _rtc.initialize(myUid: uid);
    }
    _subscribeBroadcast();
  }

  void _subscribeBroadcast() {
    _broadcastChannel?.unsubscribe();
    final channel = _service.createRoomBroadcastChannel(widget.roomCode);
    channel
      ..onBroadcast(
        event: 'capture_start',
        callback: (payload) => unawaited(_handleBroadcastCaptureStart(payload)),
      )
      ..onBroadcast(
        event: 'capture_abort',
        callback: _handleBroadcastCaptureAbort,
      )
      ..onBroadcast(
        event: 'rtc_reconnect',
        callback: (_) => unawaited(_rtc.handlePeerReconnectRequest()),
      )
      ..subscribe((status, [error]) {
        if (!mounted) return;
        setState(() {
          if (status == RealtimeSubscribeStatus.subscribed) {
            _realtimeReady = true;
            _realtimeError = null;
          } else if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut) {
            _realtimeReady = false;
            _realtimeError =
                'Realtime sync interrupted (${status.name}). Tap Reconnect or refresh if capture stays disabled.';
          }
        });
      });
    _broadcastChannel = channel;
  }

  @override
  void dispose() {
    _heartbeat?.cancel();
    _broadcastChannel?.unsubscribe();
    _rtc.dispose();
    _service.updatePresence(widget.roomCode, connected: false);
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _copyCode() async {
    await Clipboard.setData(ClipboardData(text: widget.roomCode));
    _toast('Room code ${widget.roomCode} copied!');
  }

  Future<void> _copyShareLink() async {
    final link = buildRoomShareUrl(widget.roomCode);
    await Clipboard.setData(ClipboardData(text: link));
    _toast('Shareable room link copied!');
  }

  Future<void> _initiateSyncedCapture() async {
    if (_capturing || _uploading || !_realtimeReady || _broadcastChannel == null) return;
    if (!_rtc.hasLocalCamera) {
      _toast('Allow camera access first before capturing.');
      return;
    }
    if (!_partnerCurrentlyOnline) {
      _toast('Waiting for a participant to join before capturing together.');
      return;
    }
    final uid = _service.currentUid;
    if (uid == null) return;

    final rng = Random.secure();
    final suffix = List.generate(4, (_) => rng.nextInt(36).toRadixString(36)).join();
    final sessionId = '${DateTime.now().toUtc().millisecondsSinceEpoch}_$suffix';

    try {
      final resp = await _broadcastChannel!.sendBroadcastMessage(
        event: 'capture_start',
        payload: {
          'sessionId': sessionId,
          'initiatorUid': uid,
          'initiatorName': _myDisplayName,
        },
      );
      if (resp != ChannelResponse.ok && mounted) {
        _toast('Could not send capture signal (${resp.name}). Check connection.');
      }
    } catch (e) {
      _toast('Capture broadcast failed: $e');
    }
  }

  Future<void> _handleBroadcastCaptureStart(Map<String, dynamic> payload) async {
    if (!mounted) return;
    final sessionId = payload['sessionId'] as String?;
    if (sessionId == null || sessionId.isEmpty) return;

    // Deduplicate: ignore repeated broadcast deliveries or overlapping capture starts.
    if (_capturing || _handledCaptureSessions.contains(sessionId)) return;
    _handledCaptureSessions.add(sessionId);

    if (!_rtc.hasLocalCamera) {
      _toast('Another participant started capture, but your camera is unavailable.');
      return;
    }

    setState(() {
      _capturing = true;
      _activeCaptureSessionId = sessionId;
      _countdownText = '3';
    });

    const steps = ['3', '2', '1'];
    for (var i = 0; i < steps.length; i++) {
      if (!mounted || _activeCaptureSessionId != sessionId) return;
      if (!_partnerCurrentlyOnline) {
        _abortLocalCapture('Capture cancelled — the other participant left the room.');
        return;
      }
      setState(() => _countdownText = steps[i]);
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }

    if (!mounted || _activeCaptureSessionId != sessionId) return;
    if (!_partnerCurrentlyOnline) {
      _abortLocalCapture('Capture cancelled — the other participant left the room.');
      return;
    }

    setState(() => _countdownText = 'Capture!');
    await Future<void>.delayed(const Duration(milliseconds: 140));
    if (!mounted || _activeCaptureSessionId != sessionId) return;

    try {
      final activeFilter = filters[_filterIdx];
      final bytes = await _rtc.captureFilteredFrame(activeFilter);
      if (!mounted || _activeCaptureSessionId != sessionId) return;

      setState(() {
        _countdownText = null;
        _flash = true;
        _uploading = true;
        _uploadDone = 0;
        _uploadTotal = 1;
      });
      await Future<void>.delayed(const Duration(milliseconds: 160));
      if (mounted) setState(() => _flash = false);

      await _service.uploadCapturedPhoto(
        roomCode: widget.roomCode,
        uploaderName: _myDisplayName,
        bytes: bytes,
        filterName: activeFilter.name,
        captureSessionId: sessionId,
      );
      if (mounted) {
        setState(() => _uploadDone = 1);
        _toast('Synced photo saved to Shared Memories!');
      }
    } catch (e) {
      _toast('Photo upload failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _capturing = false;
          _uploading = false;
          _countdownText = null;
          _activeCaptureSessionId = null;
        });
      }
    }
  }

  void _handleBroadcastCaptureAbort(Map<String, dynamic> payload) {
    final sessionId = payload['sessionId'] as String?;
    if (!mounted || !_capturing) return;
    if (sessionId != null && sessionId != _activeCaptureSessionId) return;
    _abortLocalCapture('Capture cancelled by participant.');
  }

  void _abortLocalCapture(String reason) {
    if (!mounted) return;
    setState(() {
      _capturing = false;
      _countdownText = null;
      _activeCaptureSessionId = null;
    });
    _toast(reason);
  }

  Future<void> _retakePair(CaptureGroup group, RoomParticipant? me) async {
    if (_capturing || _uploading || me == null) return;
    final myPhoto = group.photos.where((p) => p.uploaderUid == me.uid).firstOrNull;
    if (myPhoto != null) {
      await _deletePhoto(myPhoto, silent: true);
    }
    if (_partnerCurrentlyOnline && _rtc.hasLocalCamera && _realtimeReady) {
      await _initiateSyncedCapture();
    } else {
      _toast('Previous shot removed. Tap Capture Together when the other participant is ready.');
    }
  }

  Future<void> _takeAndUploadPhotos(String myName) async {
    if (_uploading || _buildingStrip || _capturing) return;
    final res = await Navigator.of(context).push<BoothCaptureResult>(
      fadeRoute<BoothCaptureResult>(const BoothScreen(together: true)),
    );
    if (res == null || res.shots.isEmpty || !mounted) return;

    setState(() {
      _uploading = true;
      _uploadDone = 0;
      _uploadTotal = res.shots.length;
    });
    try {
      await _service.uploadPhotos(
        roomCode: widget.roomCode,
        uploaderName: myName,
        shots: res.shots,
        filterName: res.filterName,
        onProgress: (done, total) {
          if (mounted) {
            setState(() {
              _uploadDone = done;
              _uploadTotal = total;
            });
          }
        },
      );
      _toast('Uploaded ${res.shots.length} photos to the room!');
    } catch (e) {
      _toast('Upload failed: $e');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _togglePhoto({
    required RoomPhoto photo,
    required RoomParticipant? me,
  }) async {
    if (me == null) return;
    if (photo.uploaderUid != me.uid) {
      _toast('Tap your own photos to select up to 4. ${photo.uploaderName} selects theirs!');
      return;
    }
    try {
      await _service.togglePhotoSelection(
        roomCode: widget.roomCode,
        photoId: photo.id,
        currentSelected: me.selectedPhotoIds,
      );
    } catch (e) {
      _toast(e is RoomException ? e.message : 'Could not update selection: $e');
    }
  }

  Future<void> _deletePhoto(RoomPhoto photo, {bool silent = false}) async {
    try {
      await _service.deletePhoto(photo);
      _photoFutures.remove(photo.id);
      if (!silent) _toast('Photo removed');
    } catch (e) {
      _toast(e is RoomException ? e.message : 'Could not delete photo: $e');
    }
  }

  Future<void> _confirmCloseRoom() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('End & Clean Up Room?'),
        content: const Text(
          'This removes all photos and closes this room for everyone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('End Room')),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await _service.closeAndCleanupRoom(widget.roomCode);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      _toast('Could not close room: $e');
    }
  }

  Future<void> _exitRoom() async {
    if (_capturing && _activeCaptureSessionId != null && _broadcastChannel != null) {
      try {
        await _broadcastChannel!.sendBroadcastMessage(
          event: 'capture_abort',
          payload: {'sessionId': _activeCaptureSessionId},
        );
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).pop();
  }

  List<RoomPhoto> _resolvedSelectionFor(
    RoomParticipant participant,
    List<RoomPhoto> allPhotos,
  ) {
    final byId = {for (final p in allPhotos) p.id: p};
    final selected = <RoomPhoto>[];
    for (final id in participant.selectedPhotoIds) {
      final p = byId[id];
      if (p != null) selected.add(p);
    }
    if (selected.isNotEmpty) return selected;
    return allPhotos
        .where((p) => p.uploaderUid == participant.uid)
        .take(TogetherService.maxSelectedPerParticipant)
        .toList();
  }

  Future<void> _buildCombinedStrip({
    required RoomParticipant me,
    required RoomParticipant partner,
    required List<RoomPhoto> myPhotos,
    required List<RoomPhoto> partnerPhotos,
  }) async {
    if (_buildingStrip || myPhotos.isEmpty || partnerPhotos.isEmpty) return;
    setState(() => _buildingStrip = true);
    try {
      final myBytes = await Future.wait(myPhotos.map(_service.downloadPhotoBytes));
      final partnerBytes = await Future.wait(partnerPhotos.map(_service.downloadPhotoBytes));
      final partnerDecoded = await Future.wait<ui.Image>(partnerBytes.map(decodeImage));
      if (!mounted) return;
      await Navigator.of(context).push(
        fadeRoute(
          ResultScreen(
            shots: myBytes,
            partnerImages: partnerDecoded,
            leftName: me.name,
            rightName: partner.name,
          ),
        ),
      );
    } catch (e) {
      _toast('Could not create Memory Strip: $e');
    } finally {
      if (mounted) setState(() => _buildingStrip = false);
    }
  }

  String _expiryLabel(TogetherRoom room) {
    final diff = room.expiresAt.toUtc().difference(DateTime.now().toUtc());
    if (diff.isNegative) return 'Expired';
    if (diff.inHours >= 1) return 'Expires in ${diff.inHours}h';
    return 'Expires in ${diff.inMinutes.clamp(1, 59)}m';
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeScope.of(context);
    final uid = _service.currentUid;

    return Scaffold(
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [t.bgTop, t.bgBottom],
          ),
        ),
        child: SafeArea(
          child: StreamBuilder<TogetherRoom?>(
            initialData: widget.initialRoom,
            stream: _roomStream,
            builder: (context, roomSnap) {
              final room = roomSnap.data;
              if (room == null && roomSnap.hasError) {
                return _errorState(t, roomSnap.error!);
              }
              if (room != null && (room.isClosed || room.isExpired)) {
                return _closedState(t);
              }
              if (roomSnap.connectionState != ConnectionState.waiting && room == null) {
                return _closedState(t);
              }
              return StreamBuilder<List<RoomParticipant>>(
                stream: _participantsStream,
                builder: (context, partSnap) {
                  final participants = partSnap.data ?? const <RoomParticipant>[];
                  final me = participants.cast<RoomParticipant?>().firstWhere(
                        (p) => p?.uid == uid,
                        orElse: () => null,
                      );
                  if (me != null) _myDisplayName = me.name;

                  return StreamBuilder<List<RoomPhoto>>(
                    stream: _photosStream,
                    builder: (context, photoSnap) {
                      final photos = photoSnap.data ?? const <RoomPhoto>[];
                      final now = DateTime.now();
                      final partner = participants.cast<RoomParticipant?>().firstWhere(
                            (p) => p != null && p.uid != uid && p.isOnlineAt(now),
                            orElse: () => participants.cast<RoomParticipant?>().firstWhere(
                              (p) => p != null && p.uid != uid && photos.any((ph) => ph.uploaderUid == p.uid),
                              orElse: () => participants.cast<RoomParticipant?>().firstWhere(
                                (p) => p?.uid != uid,
                                orElse: () => null,
                              ),
                            ),
                          );

                      final partnerOnline = partner != null && partner.isOnlineAt(now);
                      _partnerCurrentlyOnline = partnerOnline;
                      final targetPartnerUid = partnerOnline ? partner.uid : null;

                      if (targetPartnerUid != _lastSyncedPartnerUid) {
                        _lastSyncedPartnerUid = targetPartnerUid;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!mounted) return;
                          _rtc.syncPartner(targetPartnerUid);
                          if (targetPartnerUid == null && _capturing) {
                            _abortLocalCapture('Capture cancelled — the other participant left the room.');
                          }
                        });
                      }

                      final streamError =
                          roomSnap.error ?? partSnap.error ?? photoSnap.error ?? _realtimeError;

                      return _body(
                        t: t,
                        room: room,
                        participants: participants,
                        me: me,
                        partner: partner,
                        partnerOnline: partnerOnline,
                        photos: photos,
                        streamError: streamError,
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _errorState(BoothTheme t, Object error) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: _surfaceCard(
              t,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('⚠️', style: TextStyle(fontSize: 40)),
                  const SizedBox(height: 12),
                  Text('Could Not Load Room', style: t.serif(24, weight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(
                    '$error',
                    textAlign: TextAlign.center,
                    style: t.sans(13.5, color: t.ink.withValues(alpha: 0.85)),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: t.button, foregroundColor: t.onButton),
                    onPressed: _exitRoom,
                    child: const Text('Back to Together Booth'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _closedState(BoothTheme t) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: _surfaceCard(
              t,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🕰️', style: TextStyle(fontSize: 40)),
                  const SizedBox(height: 12),
                  Text('Room Closed or Expired', style: t.serif(24, weight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(
                    'This Memory Booth room is no longer active. Create a new room to start a fresh session.',
                    textAlign: TextAlign.center,
                    style: t.sans(14, color: t.ink.withValues(alpha: 0.8)),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: t.button, foregroundColor: t.onButton),
                    onPressed: _exitRoom,
                    child: const Text('Back to Together Booth'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _body({
    required BoothTheme t,
    required TogetherRoom? room,
    required List<RoomParticipant> participants,
    required RoomParticipant? me,
    required RoomParticipant? partner,
    required bool partnerOnline,
    required List<RoomPhoto> photos,
    Object? streamError,
  }) {
    final myName = me?.name ?? 'You';
    final isCreator = room != null && room.createdBy == _service.currentUid;
    final mySelected = me == null ? const <RoomPhoto>[] : _resolvedSelectionFor(me, photos);
    final partnerSelected =
        partner == null ? const <RoomPhoto>[] : _resolvedSelectionFor(partner, photos);
    final canCombine = me != null &&
        partner != null &&
        mySelected.isNotEmpty &&
        partnerSelected.isNotEmpty &&
        !_buildingStrip &&
        !_uploading &&
        !_capturing;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          child: Row(
            children: [
              TextButton.icon(
                onPressed: _exitRoom,
                icon: Icon(Icons.exit_to_app_rounded, color: t.ink, size: 19),
                label: Text('Exit', style: t.sans(13.5, weight: FontWeight.w700)),
              ),
              Expanded(
                child: Text(
                  'Room ${widget.roomCode}',
                  textAlign: TextAlign.center,
                  style: t.serif(22, style: t.captionItalic ? FontStyle.italic : null),
                ),
              ),
              if (isCreator)
                IconButton(
                  tooltip: 'End & clean up room',
                  onPressed: _confirmCloseRoom,
                  icon: Icon(Icons.delete_sweep_rounded, color: t.ink.withValues(alpha: 0.8)),
                )
              else
                const SizedBox(width: 64),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 780),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (streamError != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: t.accent.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: t.button),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Sync notice: $streamError',
                                style: t.sans(12.5, weight: FontWeight.w600),
                              ),
                            ),
                            if (_realtimeError != null)
                              TextButton(
                                onPressed: _subscribeBroadcast,
                                child: Text('Retry', style: t.sans(12.5, color: t.button, weight: FontWeight.w700)),
                              ),
                          ],
                        ),
                      ),
                    LiveTogetherBooth(
                      rtc: _rtc,
                      myName: myName,
                      partnerName: partner?.name,
                      partnerOnline: partnerOnline,
                      filterIdx: _filterIdx,
                      onSelectFilter: (i) {
                        setState(() => _filterIdx = i);
                        _rtc.setFilter(filters[i]);
                      },
                      countdownText: _countdownText,
                      flash: _flash,
                      capturing: _capturing,
                      uploading: _uploading,
                      realtimeReady: _realtimeReady,
                      onCaptureTogether: _initiateSyncedCapture,
                      onReconnect: () => _rtc.reconnect(
                        notifyPeerToRestart: () {
                          _broadcastChannel?.sendBroadcastMessage(
                            event: 'rtc_reconnect',
                            payload: {'by': _service.currentUid},
                          );
                        },
                      ),
                      onManualFallback: () => _takeAndUploadPhotos(myName),
                    ),
                    const SizedBox(height: 14),
                    _roomInviteCard(t, room),
                    const SizedBox(height: 12),
                    _participantsCard(t, participants, me?.uid),
                    const SizedBox(height: 14),
                    _galleryCard(
                      t: t,
                      photos: photos,
                      participants: participants,
                      me: me,
                    ),
                    const SizedBox(height: 14),
                    _combineCard(
                      t: t,
                      me: me,
                      partner: partner,
                      mySelected: mySelected,
                      partnerSelected: partnerSelected,
                      canCombine: canCombine,
                    ),
                    const SizedBox(height: 18),
                    const ThemePicker(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _roomInviteCard(BoothTheme t, TogetherRoom? room) => _surfaceCard(
        t,
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('PRIVATE ROOM CODE', style: t.sans(11, weight: FontWeight.w700, spacing: 2.2)),
                if (room != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: t.bgBottom,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: t.ink.withValues(alpha: 0.2)),
                    ),
                    child: Text(_expiryLabel(room), style: t.sans(11, weight: FontWeight.w600)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(
              widget.roomCode,
              style: t.sans(28, weight: FontWeight.w800, spacing: 8),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: t.ink,
                    side: BorderSide(color: t.ink),
                  ),
                  onPressed: _copyCode,
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  label: Text('Copy Code', style: t.sans(13.5, weight: FontWeight.w700)),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: t.button,
                    foregroundColor: t.onButton,
                  ),
                  onPressed: _copyShareLink,
                  icon: const Icon(Icons.link_rounded, size: 17),
                  label: Text('Share Room Link', style: t.sans(13.5, color: t.onButton, weight: FontWeight.w700)),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _participantsCard(
    BoothTheme t,
    List<RoomParticipant> participants,
    String? myUid,
  ) {
    final now = DateTime.now();
    return _surfaceCard(
      t,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('PARTICIPANTS', style: t.sans(11, weight: FontWeight.w700, spacing: 2.2)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              for (final p in participants)
                _participantChip(t, p, isMe: p.uid == myUid, online: p.isOnlineAt(now)),
              if (participants.length < 2)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: t.ink.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 2, color: t.button),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Waiting for Participant (${widget.roomCode})…',
                        style: t.sans(13, color: t.ink.withValues(alpha: 0.75)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _participantChip(
    BoothTheme t,
    RoomParticipant p, {
    required bool isMe,
    required bool online,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: t.bgBottom.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: isMe ? t.button : t.ink.withValues(alpha: 0.25), width: isMe ? 1.5 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: online ? const Color(0xFF2E9E5B) : t.ink.withValues(alpha: 0.3),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${p.name}${isMe ? ' (You)' : ''}',
              style: t.sans(13.5, weight: FontWeight.w700),
            ),
            const SizedBox(width: 6),
            Text(
              online ? '· Online' : '· Away',
              style: t.sans(12, color: t.ink.withValues(alpha: 0.65)),
            ),
          ],
        ),
      );

  Widget _galleryCard({
    required BoothTheme t,
    required List<RoomPhoto> photos,
    required List<RoomParticipant> participants,
    required RoomParticipant? me,
  }) {
    final pByUid = {for (final p in participants) p.uid: p};
    final groups = groupPhotosByCaptureSession(photos);
    final syncedGroups = groups.where((g) => g.sessionId != null).toList(growable: false);
    final soloPhotos = groups
        .where((g) => g.sessionId == null)
        .expand((g) => g.photos)
        .toList(growable: false);

    return _surfaceCard(
      t,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Memory Gallery (${photos.length})', style: t.serif(19, weight: FontWeight.w700)),
              ),
              if (me != null)
                Text(
                  'Your picks: ${me.selectedPhotoIds.length}/${TogetherService.maxSelectedPerParticipant}',
                  style: t.sans(12.5, weight: FontWeight.w700),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Shared memories and your captures appear side by side in real time. Tap your photos to select up to 4 for the Memory Strip, or retake a pair.',
            style: t.sans(12.5, color: t.ink.withValues(alpha: 0.72)),
          ),
          if (_uploading && _uploadTotal > 1) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: _uploadTotal > 0 ? _uploadDone / _uploadTotal : null,
              color: t.button,
              backgroundColor: t.ink.withValues(alpha: 0.12),
            ),
          ],
          const SizedBox(height: 12),
          if (photos.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: t.bgBottom.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.ink.withValues(alpha: 0.15)),
              ),
              child: Text(
                'No captures yet.\nPose together above and tap "Capture Together"!',
                textAlign: TextAlign.center,
                style: t.sans(13.5, color: t.ink.withValues(alpha: 0.7)),
              ),
            )
          else ...[
            for (var idx = 0; idx < syncedGroups.length; idx++) ...[
              _syncedPairCard(
                t: t,
                pairNumber: idx + 1,
                group: syncedGroups[idx],
                pByUid: pByUid,
                me: me,
              ),
              const SizedBox(height: 10),
            ],
            if (soloPhotos.isNotEmpty)
              LayoutBuilder(
                builder: (context, box) {
                  final cols = box.maxWidth > 540 ? 4 : 2;
                  return GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                      childAspectRatio: 4 / 3,
                    ),
                    itemCount: soloPhotos.length,
                    itemBuilder: (_, i) => _photoTile(
                      t: t,
                      photo: soloPhotos[i],
                      pByUid: pByUid,
                      me: me,
                    ),
                  );
                },
              ),
          ],
        ],
      ),
    );
  }

  Widget _syncedPairCard({
    required BoothTheme t,
    required int pairNumber,
    required CaptureGroup group,
    required Map<String, RoomParticipant> pByUid,
    required RoomParticipant? me,
  }) {
    final ordered = List<RoomPhoto>.from(group.photos)
      ..sort((a, b) {
        if (me == null) return 0;
        if (a.uploaderUid == me.uid && b.uploaderUid != me.uid) return -1;
        if (b.uploaderUid == me.uid && a.uploaderUid != me.uid) return 1;
        return 0;
      });
    final hasMine = me != null && ordered.any((p) => p.uploaderUid == me.uid);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: t.bgBottom.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.ink.withValues(alpha: 0.16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Capture #$pairNumber${group.isSyncedPair ? ' · Synced Pair' : ' · Waiting for participant shot'}',
                style: t.sans(12, weight: FontWeight.w700),
              ),
              const Spacer(),
              if (hasMine)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: (_capturing || _uploading) ? null : () => _retakePair(group, me),
                  icon: Icon(Icons.replay_rounded, size: 15, color: t.button),
                  label: Text('Retake', style: t.sans(12, color: t.button, weight: FontWeight.w700)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var i = 0; i < ordered.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: _photoTile(
                      t: t,
                      photo: ordered[i],
                      pByUid: pByUid,
                      me: me,
                    ),
                  ),
                ),
              ],
              if (ordered.length == 1) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: t.ink.withValues(alpha: 0.15)),
                      ),
                      child: Text(
                        'Participant photo\nuploading…',
                        textAlign: TextAlign.center,
                        style: t.sans(11.5, color: t.ink.withValues(alpha: 0.55)),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _photoTile({
    required BoothTheme t,
    required RoomPhoto photo,
    required Map<String, RoomParticipant> pByUid,
    required RoomParticipant? me,
  }) {
    final isMine = me != null && photo.uploaderUid == me.uid;
    final uploader = pByUid[photo.uploaderUid];
    final selectedOrder = uploader?.selectedPhotoIds.indexOf(photo.id) ?? -1;
    final isSelected = selectedOrder >= 0;

    return GestureDetector(
      onTap: () => _togglePhoto(photo: photo, me: me),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? t.button : t.ink.withValues(alpha: 0.2),
            width: isSelected ? 3 : 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            fit: StackFit.expand,
            children: [
              FutureBuilder<Uint8List>(
                future: _photoBytesFuture(photo),
                builder: (_, snap) {
                  if (snap.hasData) {
                    return Image.memory(
                      snap.data!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    );
                  }
                  if (snap.hasError) {
                    return Container(
                      color: t.bgBottom,
                      alignment: Alignment.center,
                      child: Icon(Icons.broken_image_rounded, color: t.ink.withValues(alpha: 0.4)),
                    );
                  }
                  return Container(
                    color: t.bgBottom,
                    alignment: Alignment.center,
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: t.button),
                    ),
                  );
                },
              ),
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isMine ? 'You · ${photo.filterName}' : '${photo.uploaderName} · ${photo.filterName}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              if (isSelected)
                Positioned(
                  top: 6,
                  left: 6,
                  child: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: t.button,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${selectedOrder + 1}',
                      style: TextStyle(
                        color: t.onButton,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              if (isMine)
                Positioned(
                  top: 4,
                  right: 4,
                  child: GestureDetector(
                    onTap: () => _deletePhoto(photo),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _combineCard({
    required BoothTheme t,
    required RoomParticipant? me,
    required RoomParticipant? partner,
    required List<RoomPhoto> mySelected,
    required List<RoomPhoto> partnerSelected,
    required bool canCombine,
  }) {
    final hint = partner == null
        ? 'Waiting for Participant to join the room.'
        : (mySelected.isEmpty || partnerSelected.isEmpty)
            ? 'Both participants need at least 1 photo in the room to create a Memory Strip.'
            : 'Ready! Combining ${mySelected.length} of ${me?.name ?? "your"} photos + ${partnerSelected.length} of ${partner.name}\'s photos.';

    return _surfaceCard(
      t,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Shared Memory Strip', style: t.serif(19, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(hint, style: t.sans(13, color: t.ink.withValues(alpha: 0.8))),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: t.button,
              foregroundColor: t.onButton,
              padding: const EdgeInsets.symmetric(vertical: 15),
            ),
            onPressed: canCombine && me != null && partner != null
                ? () => _buildCombinedStrip(
                      me: me,
                      partner: partner,
                      myPhotos: mySelected,
                      partnerPhotos: partnerSelected,
                    )
                : null,
            icon: _buildingStrip
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: t.onButton),
                  )
                : const Icon(Icons.auto_awesome_rounded, size: 18),
            label: Text(
              _buildingStrip ? 'Preparing Memory Strip…' : 'Create Memory Strip',
              style: t.sans(15, color: t.onButton, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _surfaceCard(BoothTheme t, {required Widget child}) => AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(t.radius.clamp(4.0, 28.0).toDouble()),
          border: Border.all(color: t.ink.withValues(alpha: 0.18)),
          boxShadow: [
            BoxShadow(color: t.ink.withValues(alpha: 0.08), blurRadius: 16, offset: const Offset(0, 6)),
          ],
        ),
        child: child,
      );
}
