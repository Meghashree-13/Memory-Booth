import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../booth_data.dart';
import '../config.dart';
import '../download.dart';
import '../strip_composer.dart';
import '../theme.dart';
import '../widgets/chips.dart';
import '../widgets/theme_picker.dart';

/// Individual: pass [shots] only. Together: also pass [partnerImages] (up to 4 decoded photos).
class ResultScreen extends StatefulWidget {
  final List<Uint8List> shots;
  final List<Uint8List>? rawShots;
  final List<ui.Image>? partnerImages;
  final int filterIdx;
  final String? leftName;
  final String? rightName;
  const ResultScreen({
    super.key,
    required this.shots,
    this.rawShots,
    this.partnerImages,
    this.filterIdx = 0,
    this.leftName,
    this.rightName,
  });
  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  late int _filterIdx = widget.filterIdx;
  int _frameIdx = 0;
  int _stickerIdx = 0;
  bool _swap = false; // together: whose photos are on the left
  List<ui.Image> _images = [];
  Uint8List? _strip;
  int _renderToken = 0;
  String? _themeId;

  bool get _together => widget.partnerImages != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final t = ThemeScope.of(context);
    if (_themeId != null && _themeId != t.id) {
      // Theme changed: each theme has its own frames/stickers/strip design, so start from its defaults.
      _frameIdx = 0;
      _stickerIdx = 0;
      _themeId = t.id;
      _render();
    }
    _themeId ??= t.id;
  }

  Future<void> _load() async {
    final source = widget.rawShots ?? widget.shots;
    final imgs = await Future.wait(source.map(decodeImage));
    if (!mounted) return;
    _images = imgs;
    await _render();
  }

  Future<void> _render() async {
    if (_images.isEmpty) return;
    final token = ++_renderToken;
    final t = ThemeScope.read(context);
    // Make sure the theme's fonts are ready before they're painted into the image.
    try {
      await GoogleFonts.pendingFonts([t.serif(30), t.sans(18)]).timeout(const Duration(seconds: 2));
    } catch (_) {}
    if (!mounted || token != _renderToken) return;
    final partner = widget.partnerImages;
    final leftLabel = widget.leftName ?? defaultUserName;
    final rightLabel = widget.rightName ?? defaultParticipantName;
    final bytes = await composeStrip(
      images: (_together && _swap) ? partner! : _images,
      partner: _together ? (_swap ? _images : partner) : null,
      filter: filters[_filterIdx],
      theme: t,
      frame: t.frames[_frameIdx],
      caption: stripCaption,
      sticker: t.stickers[_stickerIdx],
      leftName: _swap ? rightLabel : leftLabel,
      rightName: _swap ? leftLabel : rightLabel,
    );
    if (!mounted || token != _renderToken) return;
    setState(() => _strip = bytes);
  }

  String get _fileName =>
      '${_together ? 'together' : 'individual'}-memory-strip-${DateTime.now().millisecondsSinceEpoch}.png';

  void _download() {
    final b = _strip;
    if (b == null) return;
    downloadPng(b, _fileName);
    _toast('Saved to your downloads');
  }

  Future<void> _share() async {
    final b = _strip;
    if (b == null) return;
    final shared = await shareOrDownload(b, _fileName);
    if (!shared) _toast('Sharing isn\'t supported here, so it was downloaded instead.');
  }

  void _toast(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final t = ThemeScope.of(context);
    final frames = t.frames;

    final strip = AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: _strip == null
          ? SizedBox(
              height: 300,
              child: Center(child: CircularProgressIndicator(color: t.button)),
            )
          : Container(
              key: ValueKey(_strip.hashCode),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(color: t.ink.withValues(alpha: 0.3), blurRadius: 30, offset: const Offset(0, 14)),
                ],
              ),
              child: Image.memory(_strip!, gaplessPlayback: true),
            ),
    );

    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(t, 'Booth Theme'),
        const ThemePicker(),
        _label(t, 'Apply Filters'),
        ChipRow(
          labels: [for (final f in filters) f.name],
          selected: _filterIdx,
          onTap: (i) {
            setState(() => _filterIdx = i);
            _render();
          },
        ),
        _label(t, 'Choose Frames'),
        ChipRow(
          labels: [for (final f in frames) f.name],
          selected: _frameIdx,
          onTap: (i) {
            setState(() => _frameIdx = i);
            _render();
          },
        ),
        _label(t, 'Stickers'),
        ChipRow(
          labels: t.stickers,
          selected: _stickerIdx,
          onTap: (i) {
            setState(() => _stickerIdx = i);
            _render();
          },
        ),
        if (_together) ...[
          _label(t, 'Sides'),
          ChipRow(
            labels: [
              '${widget.leftName ?? defaultUserName} on the left',
              '${widget.rightName ?? defaultParticipantName} on the left',
            ],
            selected: _swap ? 1 : 0,
            onTap: (i) {
              setState(() => _swap = i == 1);
              _render();
            },
          ),
        ],
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: t.button,
                  foregroundColor: t.onButton,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                onPressed: _strip == null ? null : _share,
                icon: const Icon(Icons.share_rounded, size: 18),
                label: Text('Share Memory Strip',
                    style: t.sans(15, color: t.onButton, weight: FontWeight.w700)),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.ink,
                  side: BorderSide(color: t.ink),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                onPressed: _strip == null ? null : _download,
                icon: const Icon(Icons.download_rounded, size: 18),
                label: Text('Download Memory Strip', style: t.sans(15, weight: FontWeight.w700)),
              ),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.arrow_back_rounded, color: t.ink, size: 18),
                label: Text(_together ? 'Back' : 'Retake', style: t.sans(15, weight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ],
    );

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
          child: LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth > 820;
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 960 : 460),
                  child: Column(
                    children: [
                      Text(_together ? 'Shared Memory Strip' : 'Memory Strip Preview',
                          style: t.serif(30, style: t.captionItalic ? FontStyle.italic : null)),
                      const SizedBox(height: 18),
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: Padding(padding: const EdgeInsets.all(16), child: strip)),
                            Expanded(child: Padding(padding: const EdgeInsets.only(top: 16), child: controls)),
                          ],
                        )
                      else ...[
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: _together ? 16 : 40),
                          child: strip,
                        ),
                        const SizedBox(height: 20),
                        controls,
                      ],
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _label(BoothTheme t, String s) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(s.toUpperCase(), style: t.sans(11, weight: FontWeight.w700, spacing: 2.5)),
      );
}
