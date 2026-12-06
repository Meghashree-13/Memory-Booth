import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../booth_data.dart';
import '../filter_processor.dart';
import '../models/together_models.dart';
import '../web_camera_filter.dart';
import '../webrtc_config.dart';
import 'together_service.dart';

enum BoothConnectionState {
  waitingForPartner,
  connecting,
  connected,
  reconnecting,
  failed,
}

class TogetherRtcController extends ChangeNotifier {
  final String roomCode;
  final TogetherService _service;

  TogetherRtcController({
    required this.roomCode,
    TogetherService? service,
  }) : _service = service ?? TogetherService.instance;

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();

  MediaStream? _localStream;
  MediaStream? _remoteStream;
  RTCPeerConnection? _pc;
  StreamSubscription<List<RtcSignal>>? _signalSub;
  Timer? _reconnectTimer;

  String? _myUid;
  String? _partnerUid;
  String? _activeSessionId;
  bool _remoteDescriptionSet = false;
  bool _establishing = false;
  bool _disposed = false;
  bool _renderersReady = false;
  bool _micEnabled = true;
  bool _hasAudioTrack = false;
  bool _mirrorLocal = true;
  int _cameraIndex = 0;
  List<MediaDeviceInfo> _videoCameras = const [];
  BoothFilter _activeFilter = filters.first;

  BoothConnectionState _connectionState = BoothConnectionState.waitingForPartner;
  String? _cameraError;
  String? _connectionError;
  bool _loadingCamera = true;
  final Set<String> _processedSignalIds = {};
  final List<RTCIceCandidate> _pendingRemoteIce = [];

  BoothConnectionState get connectionState => _connectionState;
  String? get cameraError => _cameraError;
  String? get connectionError => _connectionError;
  bool get loadingCamera => _loadingCamera;
  bool get hasLocalCamera => _localStream != null && _cameraError == null;
  bool get hasRemoteVideo => _remoteStream != null;
  bool get canSwitchCamera => _videoCameras.length > 1;
  bool get micEnabled => _micEnabled && _hasAudioTrack;
  bool get hasAudioTrack => _hasAudioTrack;
  bool get mirrorLocal => _mirrorLocal;
  String? get localVideoTrackId => _localStream?.getVideoTracks().firstOrNull?.id;

  bool _isOfferer(String myUid, String partnerUid) =>
      myUid.compareTo(partnerUid) < 0;

  Future<void> initialize({required String myUid}) async {
    _myUid = myUid;
    if (!_renderersReady) {
      await localRenderer.initialize();
      await remoteRenderer.initialize();
      localRenderer.muted = true;
      _renderersReady = true;
    }
    _subscribeToSignals();
    await initLocalCamera();
  }

  void setFilter(BoothFilter filter) {
    _activeFilter = filter;
    if (kIsWeb && localVideoTrackId != null) {
      setCameraVideoFilter(filter.cssFilter, streamId: localVideoTrackId);
    }
    notifyListeners();
  }

  Future<void> initLocalCamera() async {
    if (_disposed) return;
    _loadingCamera = true;
    _cameraError = null;
    notifyListeners();

    try {
      await _stopLocalStream();
      MediaStream stream;
      try {
        stream = await navigator.mediaDevices.getUserMedia({
          'video': {
            'width': {'ideal': 1280},
            'height': {'ideal': 720},
            'facingMode': 'user',
          },
          'audio': {
            'echoCancellation': true,
            'noiseSuppression': true,
          },
        });
      } catch (_) {
        // Retry video-only if microphone permission was denied or no mic exists.
        stream = await navigator.mediaDevices.getUserMedia({
          'video': {
            'width': {'ideal': 1280},
            'height': {'ideal': 720},
            'facingMode': 'user',
          },
          'audio': false,
        });
      }

      if (_disposed) {
        await _disposeStream(stream);
        return;
      }

      _localStream = stream;
      _hasAudioTrack = stream.getAudioTracks().isNotEmpty;
      for (final t in stream.getAudioTracks()) {
        t.enabled = _micEnabled;
      }

      localRenderer.srcObject = stream;
      localRenderer.muted = true;
      await _refreshVideoDevices(currentStream: stream);

      if (kIsWeb && localVideoTrackId != null) {
        setCameraVideoFilter(_activeFilter.cssFilter, streamId: localVideoTrackId);
      }

      // If peer connection already exists, replace/attach tracks cleanly.
      if (_pc != null) {
        await _attachOrReplaceLocalTracks(stream);
      } else if (_partnerUid != null && _myUid != null) {
        if (_isOfferer(_myUid!, _partnerUid!)) {
          unawaited(_startAsOfferer(_partnerUid!));
        }
      }
    } catch (e) {
      _cameraError = _friendlyCameraError(e);
    } finally {
      if (!_disposed) {
        _loadingCamera = false;
        notifyListeners();
      }
    }
  }

  Future<void> _refreshVideoDevices({MediaStream? currentStream}) async {
    try {
      final devices = await navigator.mediaDevices.enumerateDevices();
      _videoCameras = devices
          .where((d) => d.kind == 'videoinput')
          .toList(growable: false);
      final track = currentStream?.getVideoTracks().firstOrNull;
      final activeId = track?.getSettings()['deviceId'] as String?;
      if (activeId != null) {
        final idx = _videoCameras.indexWhere((d) => d.deviceId == activeId);
        if (idx >= 0) _cameraIndex = idx;
      }
    } catch (_) {
      _videoCameras = const [];
    }
  }

  Future<void> switchCamera() async {
    if (_disposed || _videoCameras.length < 2 || _localStream == null) return;
    final nextIdx = (_cameraIndex + 1) % _videoCameras.length;
    final nextCam = _videoCameras[nextIdx];

    try {
      final newVideoStream = await navigator.mediaDevices.getUserMedia({
        'video': {
          'deviceId': {'exact': nextCam.deviceId},
          'width': {'ideal': 1280},
          'height': {'ideal': 720},
        },
        'audio': false,
      });

      if (_disposed) {
        await _disposeStream(newVideoStream);
        return;
      }

      final newTrack = newVideoStream.getVideoTracks().firstOrNull;
      if (newTrack == null) {
        await _disposeStream(newVideoStream);
        return;
      }

      final oldStream = _localStream!;
      final oldVideoTracks = oldStream.getVideoTracks();
      for (final oldTrack in oldVideoTracks) {
        await oldStream.removeTrack(oldTrack);
        await oldTrack.stop();
      }
      await oldStream.addTrack(newTrack);

      if (_pc != null) {
        final senders = await _pc!.getSenders();
        for (final sender in senders) {
          if (sender.track?.kind == 'video') {
            await sender.replaceTrack(newTrack);
          }
        }
      }

      _cameraIndex = nextIdx;
      final label = nextCam.label.toLowerCase();
      _mirrorLocal = !label.contains('back') && !label.contains('rear') && !label.contains('environment');
      localRenderer.srcObject = oldStream;

      if (kIsWeb && localVideoTrackId != null) {
        setCameraVideoFilter(_activeFilter.cssFilter, streamId: localVideoTrackId);
      }
      notifyListeners();
    } catch (e) {
      _cameraError = _friendlyCameraError(e);
      notifyListeners();
    }
  }

  void toggleMic() {
    if (!_hasAudioTrack || _localStream == null) return;
    _micEnabled = !_micEnabled;
    for (final t in _localStream!.getAudioTracks()) {
      t.enabled = _micEnabled;
    }
    notifyListeners();
  }

  Future<void> syncPartner(String? partnerUid) async {
    if (_disposed) return;
    final myUid = _myUid;
    if (myUid == null) return;

    if (partnerUid == null) {
      if (_partnerUid != null || _pc != null) {
        _partnerUid = null;
        await _closePeerConnection();
        _setConnectionState(BoothConnectionState.waitingForPartner);
      }
      return;
    }

    if (_partnerUid == partnerUid &&
        (_pc != null || _establishing) &&
        _connectionState != BoothConnectionState.failed) {
      return;
    }

    _partnerUid = partnerUid;
    _connectionError = null;

    if (_isOfferer(myUid, partnerUid)) {
      if (_localStream != null) {
        await _startAsOfferer(partnerUid);
      } else {
        _setConnectionState(BoothConnectionState.connecting);
      }
    } else {
      _setConnectionState(BoothConnectionState.connecting);
    }
  }

  Future<void> reconnect({void Function()? notifyPeerToRestart}) async {
    if (_disposed) return;
    final partnerUid = _partnerUid;
    final myUid = _myUid;
    if (partnerUid == null || myUid == null) return;

    _connectionError = null;
    await _closePeerConnection();
    await _service.clearOutgoingSignals(roomCode: roomCode);

    if (_isOfferer(myUid, partnerUid)) {
      await _startAsOfferer(partnerUid);
    } else {
      _setConnectionState(BoothConnectionState.reconnecting);
      notifyPeerToRestart?.call();
    }
  }

  Future<void> handlePeerReconnectRequest() async {
    final partnerUid = _partnerUid;
    final myUid = _myUid;
    if (_disposed || partnerUid == null || myUid == null) return;
    if (!_isOfferer(myUid, partnerUid)) return;
    await _closePeerConnection();
    await _startAsOfferer(partnerUid);
  }

  void _subscribeToSignals() {
    _signalSub?.cancel();
    _signalSub = _service.watchSignals(roomCode).listen(
      (signals) {
        for (final sig in signals) {
          if (_processedSignalIds.contains(sig.id)) continue;
          _processedSignalIds.add(sig.id);
          unawaited(_handleSignal(sig));
        }
      },
      onError: (Object err) {
        if (!_disposed) {
          _connectionError = 'Signaling error: $err';
          notifyListeners();
        }
      },
    );
  }

  Future<void> _startAsOfferer(String partnerUid) async {
    if (_disposed || _establishing || _localStream == null) return;
    _establishing = true;
    _setConnectionState(BoothConnectionState.connecting);
    try {
      await _closePeerConnection(keepState: true);
      await _service.clearOutgoingSignals(roomCode: roomCode);

      final sessionId = _newSessionId();
      _activeSessionId = sessionId;
      final pc = await _createConfiguredPeerConnection(
        partnerUid: partnerUid,
        sessionId: sessionId,
      );
      _pc = pc;

      await _attachOrReplaceLocalTracks(_localStream!);

      final offer = await pc.createOffer({
        'offerToReceiveVideo': true,
        'offerToReceiveAudio': true,
      });
      await pc.setLocalDescription(offer);

      await _service.sendSignal(
        roomCode: roomCode,
        sessionId: sessionId,
        targetUid: partnerUid,
        type: 'offer',
        payload: {
          'sdp': offer.sdp,
          'type': offer.type,
        },
      );
    } catch (e) {
      _connectionError = 'Could not start video call: $e';
      _setConnectionState(BoothConnectionState.failed);
    } finally {
      _establishing = false;
    }
  }

  Future<void> _handleSignal(RtcSignal sig) async {
    if (_disposed) return;
    final myUid = _myUid;
    if (myUid == null || sig.targetUid != myUid) return;
    if (sig.senderUid == myUid) return;

    if (sig.type == 'offer') {
      // Only handle offers addressed to us from the active partner (or newer session).
      if (_isOfferer(myUid, sig.senderUid)) return;
      await _handleOffer(sig);
      return;
    }

    if (sig.sessionId != _activeSessionId) return;

    if (sig.type == 'answer') {
      final pc = _pc;
      if (pc == null || _remoteDescriptionSet) return;
      final sdp = sig.payload['sdp'] as String?;
      final type = sig.payload['type'] as String?;
      if (sdp == null || type == null) return;
      await pc.setRemoteDescription(RTCSessionDescription(sdp, type));
      _remoteDescriptionSet = true;
      await _flushPendingIce();
    } else if (sig.type == 'ice') {
      final candidateStr = sig.payload['candidate'] as String?;
      final sdpMid = sig.payload['sdpMid'] as String?;
      final sdpMLineIndex = sig.payload['sdpMLineIndex'] as int?;
      if (candidateStr == null) return;
      final candidate = RTCIceCandidate(candidateStr, sdpMid, sdpMLineIndex);
      if (_pc != null && _remoteDescriptionSet) {
        try {
          await _pc!.addCandidate(candidate);
        } catch (_) {}
      } else {
        _pendingRemoteIce.add(candidate);
      }
    } else if (sig.type == 'bye') {
      await _closePeerConnection();
      _setConnectionState(BoothConnectionState.waitingForPartner);
    }
  }

  Future<void> _handleOffer(RtcSignal sig) async {
    if (_disposed || _establishing) return;
    _establishing = true;
    _partnerUid = sig.senderUid;
    _setConnectionState(BoothConnectionState.connecting);
    try {
      await _closePeerConnection(keepState: true);
      _activeSessionId = sig.sessionId;

      final pc = await _createConfiguredPeerConnection(
        partnerUid: sig.senderUid,
        sessionId: sig.sessionId,
      );
      _pc = pc;

      if (_localStream != null) {
        await _attachOrReplaceLocalTracks(_localStream!);
      }

      final sdp = sig.payload['sdp'] as String?;
      final type = sig.payload['type'] as String?;
      if (sdp == null || type == null) return;

      await pc.setRemoteDescription(RTCSessionDescription(sdp, type));
      _remoteDescriptionSet = true;
      await _flushPendingIce();

      final answer = await pc.createAnswer({
        'offerToReceiveVideo': true,
        'offerToReceiveAudio': true,
      });
      await pc.setLocalDescription(answer);

      await _service.sendSignal(
        roomCode: roomCode,
        sessionId: sig.sessionId,
        targetUid: sig.senderUid,
        type: 'answer',
        payload: {
          'sdp': answer.sdp,
          'type': answer.type,
        },
      );
    } catch (e) {
      _connectionError = 'Could not answer participant stream: $e';
      _setConnectionState(BoothConnectionState.failed);
    } finally {
      _establishing = false;
    }
  }

  Future<RTCPeerConnection> _createConfiguredPeerConnection({
    required String partnerUid,
    required String sessionId,
  }) async {
    final config = await WebRtcConfig.resolveRtcConfiguration(
      bearerToken: _service.currentAccessToken,
    );
    final pc = await createPeerConnection(config);

    pc.onIceCandidate = (RTCIceCandidate c) {
      if (_disposed || _activeSessionId != sessionId) return;
      final candidate = c.candidate;
      if (candidate == null || candidate.isEmpty) return;
      unawaited(
        _service.sendSignal(
          roomCode: roomCode,
          sessionId: sessionId,
          targetUid: partnerUid,
          type: 'ice',
          payload: {
            'candidate': candidate,
            'sdpMid': c.sdpMid,
            'sdpMLineIndex': c.sdpMLineIndex,
          },
        ).catchError((_) {}),
      );
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (_disposed || _activeSessionId != sessionId) return;
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams.first;
        remoteRenderer.srcObject = _remoteStream;
      } else {
        _remoteStream ??= null;
      }
      if (kIsWeb && localVideoTrackId != null) {
        setCameraVideoFilter(_activeFilter.cssFilter, streamId: localVideoTrackId);
      }
      notifyListeners();
    };

    pc.onAddStream = (MediaStream stream) {
      if (_disposed || _activeSessionId != sessionId) return;
      _remoteStream = stream;
      remoteRenderer.srcObject = stream;
      notifyListeners();
    };

    pc.onIceConnectionState = (RTCIceConnectionState state) {
      if (_disposed || _activeSessionId != sessionId) return;
      _handleIceOrPeerState(state);
    };

    pc.onConnectionState = (RTCPeerConnectionState state) {
      if (_disposed || _activeSessionId != sessionId) return;
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _reconnectTimer?.cancel();
          _connectionError = null;
          _setConnectionState(BoothConnectionState.connected);
        case RTCPeerConnectionState.RTCPeerConnectionStateConnecting:
          if (_connectionState != BoothConnectionState.connected) {
            _setConnectionState(BoothConnectionState.connecting);
          }
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          _scheduleReconnectWatch();
          _setConnectionState(BoothConnectionState.reconnecting);
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _connectionError =
              'Peer connection failed. Try Reconnect, or configure TURN if either network blocks direct P2P.';
          _setConnectionState(BoothConnectionState.failed);
        case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
          if (_partnerUid == null) {
            _setConnectionState(BoothConnectionState.waitingForPartner);
          }
        case RTCPeerConnectionState.RTCPeerConnectionStateNew:
          break;
      }
    };

    return pc;
  }

  void _handleIceOrPeerState(RTCIceConnectionState state) {
    switch (state) {
      case RTCIceConnectionState.RTCIceConnectionStateConnected:
      case RTCIceConnectionState.RTCIceConnectionStateCompleted:
        _reconnectTimer?.cancel();
        _connectionError = null;
        _setConnectionState(BoothConnectionState.connected);
      case RTCIceConnectionState.RTCIceConnectionStateChecking:
        if (_connectionState != BoothConnectionState.connected) {
          _setConnectionState(BoothConnectionState.connecting);
        }
      case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
        _scheduleReconnectWatch();
        _setConnectionState(BoothConnectionState.reconnecting);
      case RTCIceConnectionState.RTCIceConnectionStateFailed:
        _connectionError =
            'ICE negotiation failed. Check network or configure TURN credentials.';
        _setConnectionState(BoothConnectionState.failed);
      case RTCIceConnectionState.RTCIceConnectionStateClosed:
      case RTCIceConnectionState.RTCIceConnectionStateNew:
      case RTCIceConnectionState.RTCIceConnectionStateCount:
        break;
    }
  }

  void _scheduleReconnectWatch() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 5), () {
      if (_disposed) return;
      if (_connectionState == BoothConnectionState.reconnecting &&
          _partnerUid != null &&
          _myUid != null &&
          _isOfferer(_myUid!, _partnerUid!)) {
        unawaited(_startAsOfferer(_partnerUid!));
      }
    });
  }

  Future<void> _attachOrReplaceLocalTracks(MediaStream stream) async {
    final pc = _pc;
    if (pc == null) return;
    final senders = await pc.getSenders();
    for (final track in stream.getTracks()) {
      final existing = senders.where((s) => s.track?.kind == track.kind).firstOrNull;
      if (existing != null) {
        await existing.replaceTrack(track);
      } else {
        await pc.addTrack(track, stream);
      }
    }
  }

  Future<void> _flushPendingIce() async {
    final pc = _pc;
    if (pc == null || _pendingRemoteIce.isEmpty) return;
    final copy = List<RTCIceCandidate>.from(_pendingRemoteIce);
    _pendingRemoteIce.clear();
    for (final c in copy) {
      try {
        await pc.addCandidate(c);
      } catch (_) {}
    }
  }

  /// Captures the local camera's live frame and applies [activeFilter] at the
  /// pixel level so the uploaded PNG matches what the user sees.
  Future<Uint8List> captureFilteredFrame(BoothFilter activeFilter) async {
    final stream = _localStream;
    if (stream == null) {
      throw const RoomException('Camera is not active.');
    }

    Uint8List? rawBytes;
    final track = stream.getVideoTracks().firstOrNull;
    if (track == null) {
      throw const RoomException('No active video track to capture.');
    }

    if (kIsWeb && track.id != null) {
      rawBytes = await captureStreamVideoFrame(track.id!, mirror: _mirrorLocal);
    }

    if (rawBytes == null) {
      final buf = await track.captureFrame();
      rawBytes = buf.asUint8List();
    }

    return applyFilterToBytes(rawBytes, activeFilter);
  }

  Future<void> _closePeerConnection({bool keepState = false}) async {
    _reconnectTimer?.cancel();
    _activeSessionId = null;
    _remoteDescriptionSet = false;
    _pendingRemoteIce.clear();

    final pc = _pc;
    _pc = null;
    if (pc != null) {
      try {
        await pc.close();
      } catch (_) {}
      try {
        await pc.dispose();
      } catch (_) {}
    }

    if (_remoteStream != null) {
      remoteRenderer.srcObject = null;
      await _disposeStream(_remoteStream!);
      _remoteStream = null;
    }

    if (!keepState && !_disposed) {
      notifyListeners();
    }
  }

  Future<void> _stopLocalStream() async {
    final s = _localStream;
    _localStream = null;
    if (_renderersReady) {
      localRenderer.srcObject = null;
    }
    if (s != null) {
      await _disposeStream(s);
    }
  }

  Future<void> _disposeStream(MediaStream stream) async {
    for (final t in stream.getTracks()) {
      try {
        await t.stop();
      } catch (_) {}
    }
    try {
      await stream.dispose();
    } catch (_) {}
  }

  void _setConnectionState(BoothConnectionState state) {
    if (_disposed || _connectionState == state) return;
    _connectionState = state;
    notifyListeners();
  }

  String _newSessionId() {
    final rng = Random.secure();
    final suffix = List.generate(6, (_) => rng.nextInt(36).toRadixString(36)).join();
    return '${DateTime.now().millisecondsSinceEpoch}_$suffix';
  }

  String _friendlyCameraError(Object e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('notallowed') || msg.contains('permission') || msg.contains('denied')) {
      return 'Camera permission was denied. Allow camera access in your browser address bar, then tap Retry.';
    }
    if (msg.contains('notfound') || msg.contains('devicesnotfound') || msg.contains('requested device not found')) {
      return 'No camera was found on this device.';
    }
    if (msg.contains('notreadable') || msg.contains('trackstart')) {
      return 'Camera is busy in another app or tab. Close it and tap Retry.';
    }
    return 'Could not access camera: $e';
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    await _signalSub?.cancel();
    _signalSub = null;
    if (kIsWeb) {
      setCameraVideoFilter('none');
    }
    await _closePeerConnection(keepState: true);
    await _stopLocalStream();
    if (_renderersReady) {
      try {
        await localRenderer.dispose();
      } catch (_) {}
      try {
        await remoteRenderer.dispose();
      } catch (_) {}
    }
    super.dispose();
  }
}
