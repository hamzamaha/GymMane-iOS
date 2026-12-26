import 'dart:typed_data';

import 'transport.dart';

bool get transportAvailable => false;

bool get onDevice => false;

({double left, double top, double right, double bottom}) get safeArea => (left: 0, top: 0, right: 0, bottom: 0);

void keepAwake(bool on) {}

void playSound(Uint8List bytes, {double volume = 1}) {}

void stopSound() {}

Future<Reply> send(String method, String path, {Uint8List? body, Map<String, String> headers = const {}}) async =>
    const Reply.failed();

String mediaUrl(String name) => '';

String? get personName => null;

void signOut() {}

void onPageVisible(void Function() callback) {}

void beforeLeave(void Function() callback) {}

void download(String name, Uint8List bytes, String mime) {}
