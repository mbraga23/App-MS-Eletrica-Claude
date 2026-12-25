import 'dart:typed_data';

export 'native_download.dart' if (dart.library.js_interop) 'web_download.dart';

typedef Exporter =
    Future<void> Function(Uint8List bytes, String filename, String mime);
