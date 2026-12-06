import 'dart:js_interop';
import 'dart:typed_data';

// Implemented in web/index.html
@JS('downloadBytes')
external void _downloadBytes(JSUint8Array bytes, String name, String mime);

@JS('shareBytes')
external JSPromise<JSBoolean> _shareBytes(JSUint8Array bytes, String name, String mime);

@JS('pickImageBytes')
external JSPromise<JSUint8Array?> _pickImageBytes();

Future<Uint8List?> pickImageBytes() async {
  final r = await _pickImageBytes().toDart;
  return r?.toDart;
}

void downloadPng(Uint8List bytes, String name) =>
    _downloadBytes(bytes.toJS, name, 'image/png');

Future<bool> shareOrDownload(Uint8List bytes, String name) async {
  try {
    final ok = (await _shareBytes(bytes.toJS, name, 'image/png').toDart).toDart;
    if (ok) return true;
  } catch (_) {}
  downloadPng(bytes, name);
  return false;
}
