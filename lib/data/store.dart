import 'dart:typed_data';

export 'native_store.dart' if (dart.library.js_interop) 'web_store.dart';

/// Onde os dados ficam: arquivos no Android, IndexedDB no navegador.
abstract interface class LocalStore {
  Future<String?> readText(String key);
  Future<void> writeText(String key, String value);
  Future<Uint8List?> readBytes(String key);
  Future<void> writeBytes(String key, Uint8List value);
  Future<void> delete(String key);

  /// Apaga tudo. Só o site usa, ao sair da conta.
  Future<void> clear();
}

class MemoryStore implements LocalStore {
  final texts = <String, String>{};
  final files = <String, Uint8List>{};
  @override
  Future<String?> readText(String key) async => texts[key];
  @override
  Future<void> writeText(String key, String value) async => texts[key] = value;
  @override
  Future<Uint8List?> readBytes(String key) async => files[key];
  @override
  Future<void> writeBytes(String key, Uint8List value) async =>
      files[key] = value;
  @override
  Future<void> delete(String key) async {
    texts.remove(key);
    files.remove(key);
  }

  @override
  Future<void> clear() async {
    texts.clear();
    files.clear();
  }
}
