import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../booth_data.dart';
import '../services/together_rtc_controller.dart';
import '../theme.dart';
import 'chips.dart';

const bool _useHtmlElementView = bool.fromEnvironment(
  'WEBRTC_USE_HTML_ELEMENT_VIEW',
  defaultValue: false,
);

/// Dual live-camera WebRTC photobooth stage for Together mode.
class LiveTogetherBooth extends StatelessWidget {
  final TogetherRtcController rtc;
  final String myName;
  final String? partnerName;
  final bool partnerOnline;
  final int filterIdx;
  final ValueChanged<int> onSelectFilter;
  final String? countdownText;
  final bool flash;
  final bool capturing;
  final bool uploading;
  final bool realtimeReady;
  final VoidCallback onCaptureTogether;
  final VoidCallback onReconnect;
  final VoidCallback onManualFallback;

  const LiveTogetherBooth({
    super.key,
    required this.rtc,
    required this.myName,
    required this.partnerName,
    required this.partnerOnline,
    required this.filterIdx,
    required this.onSelectFilter,
    required this.countdownText,
    required this.flash,
    required this.capturing,
    required this.uploading,
    required this.realtimeReady,
    required this.onCaptureTogether,
    required this.onReconnect,
    required this.onManualFallback,
  });

  @override
  Widget build(BuildContext context) {
    final t = ThemeScope.of(context);
    return ListenableBuilder(
      listenable: rtc,
      builder: (context, _) {
        final activeFilter = filters[filterIdx];
        final canCapture = !capturing &&
            !uploading &&
            rtc.hasLocalCamera &&
            partnerOnline &&
            realtimeReady;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(t.radius.clamp(4.0, 28.0).toDouble()),
            border: Border.all(color: t.boothBorder.withValues(alpha: 0.45), width: 1.5),
            boxShadow: [
              BoxShadow(color: t.ink.withValues(alpha: 0.1), blurRadius: 20, offset: const Offset(0, 8)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _headerRow(t),
              const SizedBox(height: 12),
              _dualViewfinder(t, activeFilter),
              if (rtc.connectionError != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: t.accent.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.button),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          rtc.connectionError!,
                          style: t.sans(12, weight: FontWeight.w600),
                        ),
                      ),
                      TextButton(
                        onPressed: onReconnect,
                        child: Text('Reconnect', style: t.sans(12.5, color: t.button, weight: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              ChipRow(
                labels: [for (final f in filters) f.name],
                selected: filterIdx,
                onTap: (i) {
                  if (capturing) return;
                  onSelectFilter(i);
                },
              ),
              const SizedBox(height: 12),
              _controlsRow(t, canCapture),
            ],
          ),
        );
      },
    );
  }

  Widget _headerRow(BoothTheme t) {
    final (label, color) = switch (rtc.connectionState) {
      BoothConnectionState.waitingForPartner => ('Waiting for Participant', t.ink.withValues(alpha: 0.55)),
      BoothConnectionState.connecting => ('Connecting…', const Color(0xFFD9822B)),
      BoothConnectionState.connected => ('Connected live', const Color(0xFF2E9E5B)),
      BoothConnectionState.reconnecting => ('Reconnecting…', const Color(0xFFD9822B)),
      BoothConnectionState.failed => ('Connection failed', const Color(0xFFC8372D)),
    };

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🎥', style: TextStyle(fontSize: 18)),
            const SizedBox(width: 8),
            Text('Together Camera', style: t.serif(19, weight: FontWeight.w700)),
          ],
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: t.bgBottom,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.sans(11.5, weight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _dualViewfinder(BoothTheme t, BoothFilter activeFilter) {
    final outerRadius = t.radius.clamp(6.0, 26.0).toDouble();
    final innerRadius = (outerRadius - 6).clamp(4.0, 22.0).toDouble();

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: EdgeInsets.all((t.boothBorderWidth * 0.75).clamp(4.0, 10.0)),
      decoration: BoxDecoration(
        color: t.boothBorder,
        borderRadius: BorderRadius.circular(outerRadius),
        boxShadow: [
          BoxShadow(color: t.boothBorder.withValues(alpha: 0.28), blurRadius: 20, offset: const Offset(0, 10)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(innerRadius),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Row(
              children: [
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 3 / 4,
                    child: _localPane(t, activeFilter),
                  ),
                ),
                Container(width: 4, color: t.boothBorder),
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 3 / 4,
                    child: _remotePane(t),
                  ),
                ),
              ],
            ),
            if (countdownText != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.25),
                    alignment: Alignment.center,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 240),
                      transitionBuilder: (child, anim) =>
                          ScaleTransition(scale: anim, child: FadeTransition(opacity: anim, child: child)),
                      child: Text(
                        countdownText!,
                        key: ValueKey(countdownText),
                        textAlign: TextAlign.center,
                        style: t
                            .serif(
                              countdownText!.length > 2 ? 44 : 112,
                              color: Colors.white,
                              weight: FontWeight.w700,
                            )
                            .copyWith(
                              shadows: [
                                Shadow(color: t.boothBorder.withValues(alpha: 0.85), blurRadius: 24),
                              ],
                            ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: flash ? 0.92 : 0.0,
                  duration: const Duration(milliseconds: 120),
                  child: Container(color: Colors.white),
                ),
              ),
            ),
            Positioned(top: 8, left: 10, child: Text(t.cornerMark, style: const TextStyle(color: Colors.white70, fontSize: 15))),
            Positioned(top: 8, right: 10, child: Text(t.cornerMark, style: const TextStyle(color: Colors.white70, fontSize: 15))),
          ],
        ),
      ),
    );
  }

  Widget _localPane(BoothTheme t, BoothFilter activeFilter) {
    Widget content;
    if (rtc.loadingCamera) {
      content = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: t.button, strokeWidth: 2.5),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                'Starting camera…',
                textAlign: TextAlign.center,
                style: t.sans(12),
              ),
            ),
          ],
        ),
      );
    } else if (rtc.cameraError != null) {
      content = Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('📷', style: TextStyle(fontSize: 28)),
              const SizedBox(height: 6),
              Text(
                rtc.cameraError!,
                textAlign: TextAlign.center,
                style: t.sans(11.5).copyWith(height: 1.35),
              ),
              const SizedBox(height: 10),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: t.button,
                  foregroundColor: t.onButton,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
                onPressed: rtc.initLocalCamera,
                child: const Text('Retry Camera'),
              ),
            ],
          ),
        ),
      );
    } else if (!rtc.hasLocalCamera) {
      content = const SizedBox.shrink();
    } else {
      final video = RTCVideoView(
        rtc.localRenderer,
        mirror: rtc.mirrorLocal,
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
      );
      content = (kIsWeb && _useHtmlElementView)
          ? video
          : ColorFiltered(colorFilter: activeFilter.colorFilter, child: video);
    }

    return Container(
      color: t.surface,
      child: Stack(
        fit: StackFit.expand,
        children: [
          content,
          if (rtc.hasLocalCamera && activeFilter.softLift > 0)
            IgnorePointer(
              child: Container(
                color: const Color(0xFFFFF8F2).withValues(alpha: activeFilter.softLift * 0.45),
              ),
            ),
          if (rtc.hasLocalCamera && activeFilter.vignette > 0)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 1.05,
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: activeFilter.vignette * 0.7),
                    ],
                    stops: const [0.55, 1.0],
                  ),
                ),
              ),
            ),
          Positioned(
            left: 8,
            bottom: 8,
            right: 8,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: _nameBadge('$myName (You) · ${activeFilter.name}'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _remotePane(BoothTheme t) {
    final showVideo = rtc.hasRemoteVideo &&
        (rtc.connectionState == BoothConnectionState.connected ||
            rtc.connectionState == BoothConnectionState.reconnecting);

    return Container(
      color: t.bgBottom.withValues(alpha: 0.75),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (showVideo)
            RTCVideoView(
              rtc.remoteRenderer,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            ),
          if (!showVideo || rtc.connectionState == BoothConnectionState.reconnecting)
            Container(
              color: showVideo ? Colors.black.withValues(alpha: 0.35) : Colors.transparent,
              padding: const EdgeInsets.all(12),
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (rtc.connectionState == BoothConnectionState.waitingForPartner) ...[
                    const Text('📸', style: TextStyle(fontSize: 30)),
                    const SizedBox(height: 8),
                    Text(
                      'Waiting for Participant…',
                      textAlign: TextAlign.center,
                      style: t.sans(12.5, weight: FontWeight.w600),
                    ),
                  ] else if (rtc.connectionState == BoothConnectionState.connecting ||
                      rtc.connectionState == BoothConnectionState.reconnecting) ...[
                    CircularProgressIndicator(color: t.button, strokeWidth: 2.5),
                    const SizedBox(height: 10),
                    Text(
                      rtc.connectionState == BoothConnectionState.reconnecting
                          ? 'Reconnecting…'
                          : 'Connecting live feed…',
                      textAlign: TextAlign.center,
                      style: t.sans(12.5, color: showVideo ? Colors.white : t.ink, weight: FontWeight.w600),
                    ),
                  ] else if (rtc.connectionState == BoothConnectionState.failed) ...[
                    const Text('⚠️', style: TextStyle(fontSize: 28)),
                    const SizedBox(height: 6),
                    Text(
                      'Video connection failed',
                      textAlign: TextAlign.center,
                      style: t.sans(12.5, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: t.ink,
                        side: BorderSide(color: t.ink),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      ),
                      onPressed: onReconnect,
                      child: const Text('Reconnect'),
                    ),
                  ],
                ],
              ),
            ),
          Positioned(
            left: 8,
            bottom: 8,
            right: 8,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: _nameBadge(partnerName ?? 'Participant'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _nameBadge(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
        ),
      );

  Widget _controlsRow(BoothTheme t, bool canCapture) {
    final captureLabel = uploading
        ? 'Uploading photo…'
        : capturing
            ? 'Hold that pose…'
            : !partnerOnline
                ? 'Waiting for Participant…'
                : !realtimeReady
                    ? 'Sync connecting…'
                    : 'Capture Together';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Switch camera',
              onPressed: (capturing || !rtc.canSwitchCamera) ? null : rtc.switchCamera,
              icon: Icon(
                Icons.flip_camera_android_rounded,
                color: t.ink.withValues(alpha: rtc.canSwitchCamera ? 1 : 0.25),
              ),
            ),
            if (rtc.hasAudioTrack)
              IconButton(
                tooltip: rtc.micEnabled ? 'Mute mic' : 'Unmute mic',
                onPressed: rtc.toggleMic,
                icon: Icon(
                  rtc.micEnabled ? Icons.mic_rounded : Icons.mic_off_rounded,
                  color: rtc.micEnabled ? t.ink : t.ink.withValues(alpha: 0.45),
                ),
              ),
            if (partnerOnline)
              IconButton(
                tooltip: 'Reconnect live video',
                onPressed: capturing ? null : onReconnect,
                icon: Icon(Icons.refresh_rounded, color: t.ink.withValues(alpha: 0.8)),
              ),
            const SizedBox(width: 6),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: t.button,
                  foregroundColor: t.onButton,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: canCapture ? onCaptureTogether : null,
                icon: Icon(
                  uploading ? Icons.cloud_upload_rounded : Icons.camera_alt_rounded,
                  size: 19,
                ),
                label: Text(
                  captureLabel,
                  style: t.sans(14.5, color: t.onButton, weight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: (capturing || uploading) ? null : onManualFallback,
            icon: Icon(Icons.photo_library_outlined, size: 15, color: t.ink.withValues(alpha: 0.7)),
            label: Text(
              'Manual 4-shot upload',
              style: t.sans(12, color: t.ink.withValues(alpha: 0.72), weight: FontWeight.w600),
            ),
          ),
        ),
      ],
    );
  }
}
