import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'server/transport_stub.dart' if (dart.library.js_interop) 'server/transport_web.dart' as net;

const _channel = MethodChannel('gymmane/gallery');

Future<bool> saveImageToGallery(Uint8List png, String name) async {
  if (kIsWeb) {
    net.download(name, png, 'image/png');
    return true;
  }
  try {
    final ok = await _channel.invokeMethod<bool>('savePng', {'bytes': png, 'name': name});
    return ok ?? false;
  } catch (_) {
    return false;
  }
}
