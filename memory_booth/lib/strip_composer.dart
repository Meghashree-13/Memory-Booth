import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'booth_data.dart';
import 'filter_processor.dart';
import 'theme.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

Future<ui.Image> decodeImage(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  return (await codec.getNextFrame()).image;
}

void _text(Canvas c, String t, Offset center, TextStyle style, double maxWidth) {
  final tp = TextPainter(
    text: TextSpan(text: t, style: style),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: maxWidth);
  tp.paint(c, center - Offset(tp.width / 2, tp.height / 2));
}

Rect _coverSrc(ui.Image img, double aspect) {
  final ia = img.width / img.height;
  final centre = Offset(img.width / 2, img.height / 2);
  return ia > aspect
      ? Rect.fromCenter(center: centre, width: img.height * aspect, height: img.height.toDouble())
      : Rect.fromCenter(center: centre, width: img.width.toDouble(), height: img.width / aspect);
}

// ---- little shapes (drawn as paths so they never depend on fonts) ----
Path _heart(Offset c, double s) => Path()
  ..moveTo(c.dx, c.dy + s * 0.9)
  ..cubicTo(c.dx - s * 1.6, c.dy - s * 0.2, c.dx - s * 0.8, c.dy - s * 1.3, c.dx, c.dy - s * 0.4)
  ..cubicTo(c.dx + s * 0.8, c.dy - s * 1.3, c.dx + s * 1.6, c.dy - s * 0.2, c.dx, c.dy + s * 0.9)
  ..close();

Path _star(Offset c, double r) {
  final p = Path();
  for (var i = 0; i < 8; i++) {
    final a = -math.pi / 2 + i * math.pi / 4;
    final rr = i.isEven ? r : r * 0.35;
    final pt = Offset(c.dx + rr * math.cos(a), c.dy + rr * math.sin(a));
    i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
  }
  return p..close();
}

void _mark(Canvas c, StripStyle style, Offset at, double size, Color color) {
  final paint = Paint()..color = color;
  switch (style) {
    case StripStyle.rounded:
    case StripStyle.filmstrip:
      c.drawPath(_heart(at, size), paint);
    case StripStyle.doubleBorder:
      c.drawPath(_star(at, size * 1.3), paint);
    case StripStyle.scallop:
      for (var i = 0; i < 5; i++) {
        final a = i * 2 * math.pi / 5;
        c.drawCircle(at + Offset(math.cos(a), math.sin(a)) * size * 0.7, size * 0.55, paint);
      }
      c.drawCircle(at, size * 0.4, Paint()..color = color.withValues(alpha: 0.55));
  }
}

/// Draws the photostrip (up to 4 rows) in the active theme's style.
/// With [partner] set, each row holds two photos side by side (together mode).
Future<Uint8List> composeStrip({
  required List<ui.Image> images,
  List<ui.Image>? partner,
  required BoothFilter filter,
  required BoothTheme theme,
  required StripFrame frame,
  required String caption,
  required String sticker,
  String? leftName,
  String? rightName,
}) async {
  final together = partner != null && partner.isNotEmpty;
  final rows = together
      ? math.max(images.length, partner.length).clamp(1, 4)
      : images.length.clamp(1, 4);
  final cols = together ? 2 : 1;
  final style = theme.stripStyle;
  final side = style == StripStyle.filmstrip ? 68.0 : 36.0;
  const top = 36.0, gap = 24.0, colGap = 16.0;
  final w = together ? 960.0 : 600.0;
  final photoW = (w - 2 * side - (cols - 1) * colGap) / cols;
  final photoH = photoW * 0.75;
  final photosH = rows * photoH + (rows - 1) * gap;
  final footer = together ? 240.0 : 190.0;
  final h = top + photosH + footer;

  // Apply real pixel-level image processing to every unique slot image.
  final leftFiltered = filter.isOriginal
      ? images
      : await Future.wait(images.map((img) => applyFilterToImage(img, filter)));
  final rightFiltered = !together
      ? null
      : (filter.isOriginal
          ? partner
          : await Future.wait(partner.map((img) => applyFilterToImage(img, filter))));

  final photoR = switch (style) {
    StripStyle.rounded => 10.0,
    StripStyle.filmstrip => 2.0,
    StripStyle.doubleBorder => 6.0,
    StripStyle.scallop => 22.0,
  };
  final strokeW = switch (style) {
    StripStyle.rounded => 4.0,
    StripStyle.filmstrip => 2.0,
    StripStyle.doubleBorder => 2.5,
    StripStyle.scallop => 5.0,
  };
  final strokeColor = style == StripStyle.filmstrip ? frame.ink.withValues(alpha: 0.6) : frame.accent;

  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  final full = Rect.fromLTWH(0, 0, w, h);
  final bg = Paint()..color = frame.bg;

  // ---- background / silhouette per style ----
  switch (style) {
    case StripStyle.scallop:
      c.drawRRect(RRect.fromRectAndRadius(full.deflate(12), const Radius.circular(6)), bg);
      for (var x = 24.0; x < w - 12; x += 24) {
        c.drawCircle(Offset(x, 12), 12, bg);
        c.drawCircle(Offset(x, h - 12), 12, bg);
      }
      for (var y = 24.0; y < h - 12; y += 24) {
        c.drawCircle(Offset(12, y), 12, bg);
        c.drawCircle(Offset(w - 12, y), 12, bg);
      }
    case StripStyle.filmstrip:
      c.drawRRect(RRect.fromRectAndRadius(full, const Radius.circular(6)), bg);
      final hole = Paint()..color = frame.ink.withValues(alpha: 0.9);
      for (var y = 22.0; y < h - 40; y += 50) {
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(20, y, 22, 30), const Radius.circular(5)), hole);
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w - 42, y, 22, 30), const Radius.circular(5)), hole);
      }
    case StripStyle.doubleBorder:
      c.drawRRect(RRect.fromRectAndRadius(full, const Radius.circular(14)), bg);
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..color = frame.accent;
      c.drawRRect(RRect.fromRectAndRadius(full.deflate(10), const Radius.circular(8)), line..strokeWidth = 2.5);
      c.drawRRect(RRect.fromRectAndRadius(full.deflate(18), const Radius.circular(4)), line..strokeWidth = 1);
    case StripStyle.rounded:
      c.drawRRect(RRect.fromRectAndRadius(full, const Radius.circular(18)), bg);
  }

  // ---- photos ----
  for (var i = 0; i < rows; i++) {
    for (var col = 0; col < cols; col++) {
      final img = col == 0
          ? leftFiltered[i % leftFiltered.length]
          : rightFiltered![i % rightFiltered.length];
      final dst = Rect.fromLTWH(side + col * (photoW + colGap), top + i * (photoH + gap), photoW, photoH);
      final rr = RRect.fromRectAndRadius(dst, Radius.circular(photoR));
      c.save();
      c.clipRRect(rr);
      c.drawImageRect(
        img,
        _coverSrc(img, photoW / photoH),
        dst,
        Paint()..filterQuality = FilterQuality.high,
      );
      c.restore();
      c.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..color = strokeColor,
      );
    }
  }

  // ---- decorations ----
  if (style != StripStyle.filmstrip) {
    for (var i = 0; i < rows - 1; i++) {
      final y = top + (i + 1) * photoH + i * gap + gap / 2;
      _mark(c, style, Offset(side / 2, y), 7, frame.ink.withValues(alpha: 0.6));
      _mark(c, style, Offset(w - side / 2, y), 7, frame.ink.withValues(alpha: 0.6));
    }
  }
  if (together) {
    for (var i = 0; i < rows; i++) {
      final cy = top + i * (photoH + gap) + photoH / 2;
      c.drawCircle(Offset(w / 2, cy), 19, Paint()..color = frame.bg);
      _mark(c, style, Offset(w / 2, cy), 10, style == StripStyle.filmstrip ? frame.accent : frame.ink);
    }
  }

  // ---- footer ----
  final fy = top + photosH;
  final innerW = w - 2 * side;
  for (var i = 0; i < 5; i++) {
    _text(c, sticker, Offset(side + 40 + i * ((innerW - 80) / 4), fy + 40), const TextStyle(fontSize: 30), 60);
  }
  final cap = theme.uppercaseCaption ? caption.toUpperCase() : caption;
  _text(
    c,
    cap,
    Offset(w / 2, fy + 96),
    theme.serif(30, color: frame.ink, weight: FontWeight.w700, style: theme.captionItalic ? FontStyle.italic : null),
    innerW,
  );
  var dateY = fy + 142;
  if (together) {
    _text(c, '${leftName ?? ''}  ·  ${rightName ?? ''}', Offset(w / 2, fy + 142),
        theme.sans(22, color: frame.ink, weight: FontWeight.w700, spacing: 1), innerW);
    dateY = fy + 184;
  }
  final d = DateTime.now();
  final hh = d.hour.toString().padLeft(2, '0'), mm = d.minute.toString().padLeft(2, '0');
  _text(
    c,
    '${d.day} ${_months[d.month - 1]} ${d.year}  ·  $hh:$mm',
    Offset(w / 2, dateY),
    theme.sans(18, color: frame.ink.withValues(alpha: 0.75), weight: FontWeight.w500, spacing: 2),
    innerW,
  );

  final pic = rec.endRecording();
  final out = await pic.toImage(w.toInt(), h.toInt());
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

// ---------------- Together mode: the file one person sends to the other ----------------
// A plain PNG: 4 photos stacked, 600x450 each (600x1800 overall). No filter or frame baked in,
// so the receiving side can style the combined strip with its own theme.

Future<Uint8List> composeHalfCard(List<ui.Image> images) async {
  const w = 600.0, ph = 450.0;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  for (var i = 0; i < 4; i++) {
    final img = images[i];
    c.drawImageRect(
      img,
      _coverSrc(img, w / ph),
      Rect.fromLTWH(0, i * ph, w, ph),
      Paint()..filterQuality = FilterQuality.high,
    );
  }
  final out = await rec.endRecording().toImage(w.toInt(), (ph * 4).toInt());
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// Messaging apps may resize/recompress the file, so accept anything close to 1:3.
bool looksLikeHalfCard(ui.Image i) {
  final r = i.height / i.width;
  return r > 2.85 && r < 3.15;
}

Future<List<ui.Image>> sliceHalfCard(ui.Image card) async {
  final out = <ui.Image>[];
  final sh = card.height / 4;
  for (var i = 0; i < 4; i++) {
    final rec = ui.PictureRecorder();
    Canvas(rec).drawImageRect(
      card,
      Rect.fromLTWH(0, i * sh, card.width.toDouble(), sh),
      Rect.fromLTWH(0, 0, 600, 450),
      Paint()..filterQuality = FilterQuality.high,
    );
    out.add(await rec.endRecording().toImage(600, 450));
  }
  return out;
}
