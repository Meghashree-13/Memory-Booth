import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../booth_data.dart';
import '../filter_processor.dart';
import '../main.dart' show fadeRoute;
import '../theme.dart';
import '../web_camera_filter.dart';
import '../widgets/chips.dart';
import '../widgets/theme_picker.dart';
import 'result_screen.dart';

class BoothCaptureResult {
  final List<Uint8List> shots;
  final String filterName;
  const BoothCaptureResult({required this.shots, required this.filterName});
}

/// Individual mode: captures 4 photos, then opens the result screen.
/// Together mode (`together = true`): captures 4 filtered photos and pops them back
/// to the Together room as a [BoothCaptureResult].
class BoothScreen extends StatefulWidget {
  final bool together;
  const BoothScreen({super.key, this.together = false});
  @override
  State<BoothScreen> createState() => _BoothScreenState();
}

class _BoothScreenState extends State<BoothScreen> {
  List<CameraDescription> _cams = [];
  CameraController? _ctrl;
  int _camIndex = 0;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  int? _count;
  bool _flash = false;
  int _shot = 0;
  int _filterIdx = 0;
  final List<Uint8List> _shots = [];
  final List<Uint8List> _rawShots = [];

  @override
  void initState() {
    super.initState();
    _init(); // camera starts only here, never blocks the welcome screen
  }

  @override
  void dispose() {
    setCameraVideoFilter('none');
    _ctrl?.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (_cams.isEmpty) {
        _cams = await availableCameras().timeout(const Duration(seconds: 20));
        if (_cams.isEmpty) throw CameraException('noCamera', 'No camera was found on this device.');
        final i = _cams.indexWhere((c) => c.lensDirection == CameraLensDirection.front);
        _camIndex = i >= 0 ? i : 0;
      }
      final old = _ctrl;
      _ctrl = null;
      if (mounted) setState(() {});
      await old?.dispose();
      final c = CameraController(_cams[_camIndex], ResolutionPreset.high, enableAudio: false);
      try {
        await c.initialize().timeout(const Duration(seconds: 20));
      } catch (_) {
        await c.dispose();
        rethrow;
      }
      _ctrl = c;
      setCameraVideoFilter(filters[_filterIdx].cssFilter);
    } on CameraException catch (e) {
      final code = e.code.toLowerCase();
      _error = (code.contains('denied') || code.contains('permission'))
          ? 'Camera access was blocked.\nTap the lock icon in your browser\'s address bar, allow the camera, then try again.'
          : (e.description ?? 'Could not start the camera (${e.code}).');
    } on TimeoutException {
      _error = 'The camera is taking too long to start.\nCheck for a permission prompt in your browser, then try again.';
    } catch (e) {
      _error = 'Could not start the camera.\n$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  void _flip() {
    if (_busy || _cams.length < 2) return;
    _camIndex = (_camIndex + 1) % _cams.length;
    _init();
  }

  Future<void> _startSession() async {
    final c = _ctrl;
    if (_busy || c == null || !c.value.isInitialized) return;
    setState(() {
      _busy = true;
      _shots.clear();
      _rawShots.clear();
      _shot = 0;
    });
    final activeFilter = filters[_filterIdx];
    try {
      for (var i = 0; i < 4; i++) {
        if (!mounted) return;
        setState(() => _shot = i + 1);
        for (var n = 3; n >= 1; n--) {
          if (!mounted) return;
          setState(() => _count = n);
          await Future.delayed(const Duration(seconds: 1));
        }
        if (!mounted) return;
        setState(() => _count = null);
        final f = await c.takePicture();
        final rawBytes = await f.readAsBytes();
        final filteredBytes = await applyFilterToBytes(rawBytes, activeFilter);
        _rawShots.add(rawBytes);
        _shots.add(filteredBytes);
        if (!mounted) return;
        setState(() => _flash = true);
        await Future.delayed(const Duration(milliseconds: 160));
        if (mounted) setState(() => _flash = false);
        await Future.delayed(const Duration(milliseconds: 700));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Photo failed: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _count = null;
        });
      }
    }
    if (!mounted || _shots.length != 4) return;
    if (widget.together) {
      Navigator.of(context).pop(
        BoothCaptureResult(
          shots: List<Uint8List>.of(_shots),
          filterName: activeFilter.name,
        ),
      );
    } else {
      await Navigator.of(context).push(
        fadeRoute(
          ResultScreen(
            shots: List.of(_shots),
            rawShots: List.of(_rawShots),
            filterIdx: _filterIdx,
          ),
        ),
      );
      if (mounted) {
        setState(() => _shot = 0);
        setCameraVideoFilter(filters[_filterIdx].cssFilter);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeScope.of(context);
    return Scaffold(
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [t.bgBottom, t.bgTop],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: _busy ? null : () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back_rounded, color: t.ink),
                    ),
                    Expanded(
                      child: Text(widget.together ? 'Your 4 Photos' : 'Individual Booth',
                          textAlign: TextAlign.center,
                          style: t.serif(22, style: t.captionItalic ? FontStyle.italic : null)),
                    ),
                    IconButton(
                      onPressed: (_busy || _cams.length < 2) ? null : _flip,
                      icon: Icon(Icons.flip_camera_android_rounded,
                          color: t.ink.withValues(alpha: _cams.length < 2 ? 0.2 : 1)),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: AspectRatio(aspectRatio: 3 / 4, child: _viewfinder(t)),
                    ),
                  ),
                ),
              ),
              if (!_busy) ...[
                const ThemePicker(),
                const SizedBox(height: 8),
              ],
              ChipRow(
                labels: [for (final f in filters) f.name],
                selected: _filterIdx,
                onTap: (i) {
                  if (_busy) return;
                  setState(() => _filterIdx = i);
                  setCameraVideoFilter(filters[i].cssFilter);
                },
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 1; i <= 4; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: t.radius > 10 ? BoxShape.circle : BoxShape.rectangle,
                        color: (i <= _shot && _busy) ? t.button : t.ink.withValues(alpha: 0.18),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _captureButton(t),
              const SizedBox(height: 14),
            ],
          ),
        ),
      ),
    );
  }

  Widget _captureButton(BoothTheme t) {
    final ready = _ctrl != null && !_loading && _error == null;
    final shape = t.radius > 10 ? BoxShape.circle : BoxShape.rectangle;
    return Tooltip(
      message: 'Capture',
      child: GestureDetector(
        onTap: ready ? _startSession : null,
        child: AnimatedOpacity(
          opacity: ready && !_busy ? 1 : 0.4,
          duration: const Duration(milliseconds: 200),
          child: Container(
            width: 76,
            height: 76,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(shape: shape, border: Border.all(color: t.button, width: 3)),
            child: Container(
              decoration: BoxDecoration(shape: shape, color: t.button),
              child: Icon(Icons.camera_alt_rounded, color: t.onButton, size: 28),
            ),
          ),
        ),
      ),
    );
  }

  Widget _viewfinder(BoothTheme t) {
    final inner = (t.radius - t.boothBorderWidth).clamp(0.0, 60.0).toDouble();
    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      decoration: BoxDecoration(
        color: t.boothBorder,
        borderRadius: BorderRadius.circular(t.radius),
        boxShadow: [
          BoxShadow(color: t.boothBorder.withValues(alpha: 0.3), blurRadius: 30, offset: const Offset(0, 14)),
        ],
      ),
      padding: EdgeInsets.all(t.boothBorderWidth),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(inner),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: t.surface),
            _body(t),
            if (filters[_filterIdx].softLift > 0)
              IgnorePointer(
                child: Container(
                  color: const Color(0xFFFFF8F2).withValues(alpha: filters[_filterIdx].softLift * 0.45),
                ),
              ),
            if (filters[_filterIdx].vignette > 0)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      radius: 1.05,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: filters[_filterIdx].vignette * 0.7),
                      ],
                      stops: const [0.55, 1.0],
                    ),
                  ),
                ),
              ),
            if (_count != null)
              Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  transitionBuilder: (child, anim) =>
                      ScaleTransition(scale: anim, child: FadeTransition(opacity: anim, child: child)),
                  child: Text('$_count',
                      key: ValueKey(_count),
                      style: t.serif(150, color: Colors.white, weight: FontWeight.w700).copyWith(
                        shadows: [Shadow(color: t.boothBorder.withValues(alpha: 0.7), blurRadius: 24)],
                      )),
                ),
              ),
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: _flash ? 0.9 : 0,
                duration: const Duration(milliseconds: 120),
                child: Container(color: Colors.white),
              ),
            ),
            Positioned(top: 10, left: 12, child: Text(t.cornerMark, style: const TextStyle(color: Colors.white70, fontSize: 18))),
            Positioned(top: 10, right: 12, child: Text(t.cornerMark, style: const TextStyle(color: Colors.white70, fontSize: 18))),
            Positioned(bottom: 10, left: 12, child: Text(t.cornerMark, style: const TextStyle(color: Colors.white70, fontSize: 18))),
            Positioned(bottom: 10, right: 12, child: Text(t.cornerMark, style: const TextStyle(color: Colors.white70, fontSize: 18))),
          ],
        ),
      ),
    );
  }

  Widget _body(BoothTheme t) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: t.button, strokeWidth: 3),
            const SizedBox(height: 16),
            Text('Allow the camera when your browser asks ${t.cornerMark}',
                textAlign: TextAlign.center, style: t.sans(14)),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('📷', style: TextStyle(fontSize: 40)),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center, style: t.sans(14).copyWith(height: 1.5)),
              const SizedBox(height: 18),
              FilledButton(onPressed: _init, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    final c = _ctrl;
    if (c == null || !c.value.isInitialized) return const SizedBox.shrink();
    final ar = c.value.aspectRatio;
    final preview = FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(width: 1000, height: 1000 / ar, child: CameraPreview(c)),
    );
    // On web, CameraPreview renders a DOM <video> element filtered via CSS in setCameraVideoFilter.
    // On native platforms, ColorFiltered applies the matching color matrix to the Flutter texture.
    return kIsWeb ? preview : ColorFiltered(colorFilter: filters[_filterIdx].colorFilter, child: preview);
  }
}
