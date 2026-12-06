import 'dart:js_interop';
import 'dart:typed_data';

@JS('setCameraVideoFilter')
external void _setCameraVideoFilter(String cssFilter, String? streamId);

@JS('captureStreamVideoFrame')
external JSPromise<JSUint8Array?> _captureStreamVideoFrame(String streamId, bool mirror);

void setCameraVideoFilter(String cssFilter, {String? streamId}) {
  try {
    _setCameraVideoFilter(cssFilter, streamId);
  } catch (_) {}
}

Future<Uint8List?> captureStreamVideoFrame(String streamId, {bool mirror = false}) async {
  try {
    final res = await _captureStreamVideoFrame(streamId, mirror).toDart;
    return res?.toDart;
  } catch (_) {
    return null;
  }
}
