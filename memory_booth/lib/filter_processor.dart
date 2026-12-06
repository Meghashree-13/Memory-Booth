import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'booth_data.dart';

int _clampByte(double v) {
  if (v <= 0) return 0;
  if (v >= 255) return 255;
  return v.round();
}

/// Applies [filter] directly to raw RGBA8888 pixel bytes in-place and returns
/// the mutated buffer. Used both for live image capture and photostrip rendering.
Uint8List applyFilterToRgbaPixels(
  Uint8List rgba,
  int width,
  int height,
  BoothFilter filter,
) {
  if (filter.isOriginal || width <= 0 || height <= 0) return rgba;

  final m = filter.matrix;
  final hasMatrix = m != null && m.length == 20;
  final m0 = hasMatrix ? m[0] : 1.0;
  final m1 = hasMatrix ? m[1] : 0.0;
  final m2 = hasMatrix ? m[2] : 0.0;
  final m4 = hasMatrix ? m[4] : 0.0;

  final m5 = hasMatrix ? m[5] : 0.0;
  final m6 = hasMatrix ? m[6] : 1.0;
  final m7 = hasMatrix ? m[7] : 0.0;
  final m9 = hasMatrix ? m[9] : 0.0;

  final m10 = hasMatrix ? m[10] : 0.0;
  final m11 = hasMatrix ? m[11] : 0.0;
  final m12 = hasMatrix ? m[12] : 1.0;
  final m14 = hasMatrix ? m[14] : 0.0;

  final vignette = filter.vignette;
  final softLift = filter.softLift;
  final halfW = width * 0.5;
  final halfH = height * 0.5;

  for (var y = 0; y < height; y++) {
    final ny = (y - halfH) / halfH;
    final ny2 = ny * ny;
    final rowOffset = y * width * 4;
    for (var x = 0; x < width; x++) {
      final idx = rowOffset + x * 4;
      final r = rgba[idx].toDouble();
      final g = rgba[idx + 1].toDouble();
      final b = rgba[idx + 2].toDouble();

      var nr = m0 * r + m1 * g + m2 * b + m4;
      var ng = m5 * r + m6 * g + m7 * b + m9;
      var nb = m10 * r + m11 * g + m12 * b + m14;

      if (softLift > 0) {
        nr = nr + (255.0 - nr) * softLift * 0.35;
        ng = ng + (255.0 - ng) * softLift * 0.30;
        nb = nb + (255.0 - nb) * softLift * 0.35;
      }

      if (vignette > 0) {
        final nx = (x - halfW) / halfW;
        final distSq = (nx * nx + ny2) * 0.5;
        final shade = 1.0 - vignette * math.pow(distSq.clamp(0.0, 1.0), 1.35);
        nr *= shade;
        ng *= shade;
        nb *= shade;
      }

      rgba[idx] = _clampByte(nr);
      rgba[idx + 1] = _clampByte(ng);
      rgba[idx + 2] = _clampByte(nb);
    }
  }
  return rgba;
}

/// Applies [filter] to an already-decoded [ui.Image] at the pixel level.
Future<ui.Image> applyFilterToImage(ui.Image source, BoothFilter filter) async {
  if (filter.isOriginal) return source;
  final byteData = await source.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (byteData == null) return source;

  final rgba = Uint8List.fromList(byteData.buffer.asUint8List());
  applyFilterToRgbaPixels(rgba, source.width, source.height, filter);

  final completer = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    source.width,
    source.height,
    ui.PixelFormat.rgba8888,
    completer.complete,
  );
  return completer.future;
}

/// Decodes encoded image [bytes] (JPEG/PNG/WebP), processes pixels with [filter],
/// and returns PNG bytes with the filter permanently baked in.
Future<Uint8List> applyFilterToBytes(Uint8List bytes, BoothFilter filter) async {
  if (filter.isOriginal) return bytes;
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final filtered = await applyFilterToImage(frame.image, filter);
  final encoded = await filtered.toByteData(format: ui.ImageByteFormat.png);
  if (encoded == null) return bytes;
  return encoded.buffer.asUint8List();
}
