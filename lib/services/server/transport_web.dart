import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'transport.dart';

bool get transportAvailable => true;

@JS('gmOnDevice')
external JSBoolean? get _onDevice;

@JS('gmSafeArea')
external JSNumber _safeArea(JSString side);

@JS('gmKeepAwake')
external void _keepAwake(JSBoolean on);

@JS('gmPlay')
external void _play(JSUint8Array bytes, JSNumber volume);

@JS('gmStop')
external void _stop();

@JS('gmShare')
external JSBoolean _share(JSString name, JSUint8Array bytes, JSString mime);

/// True when the data lives on this device (web/sw.js) instead of on a server.
final bool onDevice = _onDevice?.toDart ?? false;

({double left, double top, double right, double bottom}) get safeArea {
  if (!onDevice) return (left: 0, top: 0, right: 0, bottom: 0);
  double side(String name) => _safeArea(name.toJS).toDartDouble;
  return (left: side('Left'), top: side('Top'), right: side('Right'), bottom: side('Bottom'));
}

void keepAwake(bool on) {
  if (onDevice) _keepAwake(on.toJS);
}

void playSound(Uint8List bytes, {double volume = 1}) {
  if (onDevice) _play(bytes.toJS, volume.toJS);
}

void stopSound() {
  if (onDevice) _stop();
}

String _url(String path) => Uri.parse(web.document.baseURI).resolve(path).toString();

String? get personName {
  final tag = web.document.querySelector('meta[name="gymmane-person"]');
  final name = tag?.getAttribute('content')?.trim();
  return name == null || name.isEmpty ? null : name;
}

String mediaUrl(String name) => _url('api/media/${Uri.encodeComponent(name)}');

Future<Reply> send(String method, String path, {Uint8List? body, Map<String, String> headers = const {}}) async {
  try {
    final h = web.Headers();
    headers.forEach((k, v) => h.append(k, v));
    final res = await web.window
        .fetch(
          _url(path).toJS,
          web.RequestInit(
            method: method,
            headers: h,
            body: body?.toJS,
            credentials: 'same-origin',
            cache: 'no-store',
          ),
        )
        .toDart;
    if (res.status == 401) web.window.location.reload();
    final buffer = await res.arrayBuffer().toDart;
    return Reply(res.status, buffer.toDart.asUint8List(), {
      'x-gymmane-rev': res.headers.get('x-gymmane-rev') ?? '',
      'x-gymmane-source': res.headers.get('x-gymmane-source') ?? '',
      'content-type': res.headers.get('content-type') ?? '',
    });
  } catch (_) {
    return const Reply.failed();
  }
}

void signOut() => web.window.location.assign(_url('logout'));

void onPageVisible(void Function() callback) {
  web.document.addEventListener(
    'visibilitychange',
    ((web.Event _) {
      if (web.document.visibilityState == 'visible') callback();
    }).toJS,
  );
}

void beforeLeave(void Function() callback) {
  web.window.addEventListener('pagehide', ((web.Event _) => callback()).toJS);
}

void download(String name, Uint8List bytes, String mime) {
  if (onDevice && _share(name.toJS, bytes.toJS, mime.toJS).toDart) return;
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = name
    ..style.display = 'none';
  web.document.body?.append(a);
  a.click();
  a.remove();
  Future<void>.delayed(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
}
